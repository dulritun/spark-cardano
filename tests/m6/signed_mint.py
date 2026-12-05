# SPDX-License-Identifier: Apache-2.0
# File: signed_mint.py
# Abstract: Mint and burn a single issuer-authorized test token on a disposable
#   Conway node and verify rejected submissions preserve the input and collateral.

import argparse
import json
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tests/m2/testnet"))
from spend import cli, query_utxos, sign, tx_id, wait_for_output

TOKEN = "535043"


def run_test(work, address, funding_key, existing_issuer):
    work.mkdir()
    issuer = existing_issuer or work / "issuer.skey"
    vkey = work / "issuer.vkey"
    if existing_issuer:
        cli("key", "verification-key", "--signing-key-file", issuer, "--verification-key-file", vkey)
    else:
        cli("address", "key-gen", "--signing-key-file", issuer, "--verification-key-file", vkey)
    key_hash = cli("address", "key-hash", "--payment-verification-key-file", vkey).stdout.strip()
    funding_vkey = work / "funding.vkey"
    cli("key", "verification-key", "--signing-key-file", funding_key, "--verification-key-file", funding_vkey)
    funding_hash = cli("address", "key-hash", "--payment-verification-key-file", funding_vkey).stdout.strip()
    if funding_hash == key_hash:
        raise ValueError("the test requires independent issuer and fee-payer keys")
    script = work / "issued.plutus"
    subprocess.run([ROOT / "scripts/spc", "build", ROOT / "examples/minting/minting.gpr",
                    "--entry", "Issued_Token", "--target", "plutus-v3-minting",
                    "--param-bytes", key_hash, "--param-bytes", TOKEN, "-o", script], check=True)
    policy = cli("hash", "script", "--script-file", script).stdout.strip()
    funding = next(ref for ref, u in query_utxos("--address", address).items()
                   if set(u["value"]) == {"lovelace"} and u["value"]["lovelace"] > 20_000_000)
    setup = work / "fund.body"
    cli("conway", "transaction", "build", "--tx-in", funding, "--tx-out", f"{address}+10000000",
        "--tx-out", f"{address}+6000000", "--change-address", address, "--out-file", setup)
    funded = sign(setup, funding_key)
    cli("conway", "transaction", "submit", "--tx-file", funded)
    funding_id = tx_id(funded)
    source, collateral = funding_id + "#0", funding_id + "#1"
    reserve = wait_for_output(collateral)
    protocol = work / "protocol.json"
    cli("conway", "query", "protocol-parameters", "--out-file", protocol)
    report = {"policyId": policy, "tokenName": TOKEN, "issuer": key_hash, "setup": funding_id, "steps": []}
    for action, quantity in ((0, 1), (1, -1)):
        original = wait_for_output(source)
        assert original["address"] == address and reserve["value"] == {"lovelace": 6_000_000}
        before = original["value"]["lovelace"]
        assert original["value"] == ({"lovelace": before, policy: {TOKEN: 1}}
                                     if action else {"lovelace": before})
        rejected = []

        def submit(label, redeemer, required, sign_issuer, expected):
            out = f"{address}+{before - 1_000_000}"
            if quantity > 0:
                out += f"+1 {policy}.{TOKEN}"
            body, signed = work / (label + ".tx"), work / (label + ".signed")
            cli("conway", "transaction", "build-raw", "--script-valid", "--tx-in", source,
                "--tx-in-collateral", collateral, "--mint", f"{quantity} {policy}.{TOKEN}",
                "--mint-script-file", script, "--mint-redeemer-value", str(redeemer),
                "--mint-execution-units", "(1000000000,3000000)", "--required-signer-hash", required,
                "--tx-out", out, "--fee", "1000000", "--protocol-params-file", protocol, "--out-file", body)
            extra = ["--signing-key-file", issuer] if sign_issuer else []
            cli("conway", "transaction", "sign", "--tx-body-file", body, "--signing-key-file",
                funding_key, *extra, "--out-file", signed)
            res = cli("conway", "transaction", "submit", "--tx-file", signed, check=False)
            if expected:
                msg = res.stderr + res.stdout
                if not res.returncode or any(x not in msg for x in expected) or "overspending" in msg.lower():
                    raise RuntimeError(f"unexpected ledger decision for {label}: {msg}")
                if query_utxos("--tx-in", source, "--tx-in", collateral) != {source: original, collateral: reserve}:
                    raise RuntimeError(f"{label} altered the input or collateral")
                rejected.append(label)
            elif res.returncode:
                raise RuntimeError(f"{label} failed: {res.stderr}")
            return tx_id(signed)

        script_failure = ("ValidationTagMismatch", "FailedUnexpectedly")
        submit("wrong-signer", action, funding_hash, False, script_failure)
        submit("missing-witness", action, key_hash, False, ("MissingVKeyWitnesses",))
        submit("wrong-redeemer", 1 - action, key_hash, True, script_failure)
        tid = submit("accepted", action, key_hash, True, None)
        source = tid + "#0"
        payout = wait_for_output(source)
        value = {"lovelace": before - 1_000_000}
        if quantity == 1:
            value[policy] = {TOKEN: 1}
        if payout["address"] != address or payout["value"] != value or query_utxos("--tx-in", collateral) != {collateral: reserve}:
            raise RuntimeError("incorrect mint or burn settlement")
        report["steps"].append({"quantity": quantity, "txid": tid, "rejected": rejected})
    print("Minting verification " + json.dumps(report), flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("work", type=Path)
    parser.add_argument("address")
    parser.add_argument("funding_key", type=Path)
    parser.add_argument("--issuer-key", type=Path)
    args = parser.parse_args()
    run_test(args.work, args.address, args.funding_key, args.issuer_key)
