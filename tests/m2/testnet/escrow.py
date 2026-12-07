# SPDX-License-Identifier: Apache-2.0
# File: escrow.py
# Abstract: Exercise native escrow authorization and exact payouts with separate
#   buyer, seller and fee-payer keys on a disposable Conway network.

import json
from pathlib import Path
import sys
import time

from spend import cli, query_utxos, sign, tx_id, wait_for_output


DEPOSIT = 10_000_000
COLLATERAL = 5_000_000
FEE_INPUT = 4_000_000
FUNDING_INPUTS = 4
FEE = 1_000_000


def identity(directory, role):
    skey, vkey = directory / f"{role}.skey", directory / f"{role}.vkey"
    cli("address", "key-gen", "--verification-key-file", vkey, "--signing-key-file", skey)
    key_hash = cli("address", "key-hash", "--payment-verification-key-file", vkey).stdout.strip()
    address = cli("address", "build", "--payment-verification-key-file", vkey).stdout.strip()
    return {"key": skey, "hash": key_hash, "address": address}


def check_action(directory, validator, fee_address, fee_key, buyer, seller, action):
    directory.mkdir()
    script_address = cli("address", "build", "--payment-script-file", validator).stdout.strip()
    deadline = (int(time.time()) + 86_400) * 1000 if action == 0 else 1
    datum = {"constructor": 0, "fields": [
        {"bytes": buyer["hash"]}, {"bytes": seller["hash"]}, {"int": deadline},
    ]}
    datum_path = directory / "datum.json"
    datum_path.write_text(json.dumps(datum))
    funding = next((ref for ref, utxo in query_utxos("--address", fee_address).items()
                    if set(utxo["value"]) == {"lovelace"}
                    and utxo["value"]["lovelace"] > DEPOSIT + COLLATERAL + FUNDING_INPUTS * FEE_INPUT + FEE), None)
    if funding is None:
        raise RuntimeError("fee payer needs a funded ADA-only input for the escrow test")
    body = directory / "lock.body"
    cli("conway", "transaction", "build", "--tx-in", funding, "--tx-out", f"{script_address}+{DEPOSIT}",
        "--tx-out-inline-datum-file", datum_path, "--tx-out", f"{fee_address}+{COLLATERAL}",
        *(["--tx-out", f"{fee_address}+{FEE_INPUT}"] * FUNDING_INPUTS),
        "--change-address", fee_address, "--out-file", body)
    signed = sign(body, fee_key)
    lock_id = tx_id(signed)
    cli("conway", "transaction", "submit", "--tx-file", signed)
    locked, collateral = f"{lock_id}#0", f"{lock_id}#1"
    funding_refs = [f"{lock_id}#{i + 2}" for i in range(FUNDING_INPUTS)]
    funding_args = [arg for ref in funding_refs for arg in ("--tx-in", ref)]
    all_inputs = ["--tx-in", locked, "--tx-in", collateral, *funding_args]
    lock = wait_for_output(locked)
    if (lock["address"], lock["inlineDatum"], lock["value"]) != (script_address, datum, {"lovelace": DEPOSIT}):
        raise RuntimeError("escrow lock did not confirm as specified")
    original = query_utxos(*all_inputs)
    for ref in [collateral, *funding_refs]:
        amount = COLLATERAL if ref == collateral else FEE_INPUT
        if original[ref]["address"] != fee_address or original[ref]["value"] != {"lovelace": amount}:
            raise RuntimeError("unexpected escrow funding or collateral")
    protocol = directory / "protocol.json"
    cli("conway", "query", "protocol-parameters", "--out-file", protocol)
    recipient = seller if action == 0 else buyer
    other = buyer if action == 0 else seller
    def validity_bounds():
        # This accelerated chain guarantees only a 75-slot forecast. Compute
        # each transaction's upper bound near the current tip, after its lock.
        tip = json.loads(cli("conway", "query", "tip").stdout)["slot"]
        return ["--invalid-hereafter", str(tip + 50)] if action == 0 else ["--invalid-before", str(tip)]

    def submit(label, required, witness, payout_to, amount, bounds, expected=None):
        body = directory / f"{label}.body"
        required_args = ["--required-signer-hash", required["hash"]] if required else []
        cli("conway", "transaction", "build-raw", "--script-valid", "--tx-in", locked,
            "--tx-in-script-file", validator, "--tx-in-inline-datum-present",
            "--tx-in-redeemer-value", str(action), "--tx-in-execution-units", "(1000000000,3000000)",
            *funding_args, "--tx-in-collateral", collateral, *required_args, *bounds,
            "--tx-out", f"{payout_to['address']}+{amount}",
            "--tx-out", f"{fee_address}+{DEPOSIT + FUNDING_INPUTS * FEE_INPUT - amount - FEE}", "--fee", str(FEE),
            "--protocol-params-file", protocol, "--out-file", body)
        signed = body.with_suffix(".signed")
        keys = ["--signing-key-file", witness["key"]] if witness else []
        cli("conway", "transaction", "sign", "--tx-body-file", body, "--signing-key-file", fee_key,
            *keys, "--out-file", signed)
        result = cli("conway", "transaction", "submit", "--tx-file", signed, check=False)
        if expected is None:
            if result.returncode:
                raise RuntimeError(f"valid {label} escrow spend failed: {result.stderr}")
            return tx_id(signed)
        diagnostic = result.stderr + result.stdout
        if (not result.returncode or any(token not in diagnostic for token in expected)
                or "overspending" in diagnostic.lower()):
            raise RuntimeError(f"expected {expected} for {label}: {diagnostic}")
        if query_utxos(*all_inputs) != original:
            raise RuntimeError(f"rejected {label} spend changed an input or collateral")
        print(f"Escrow action {action} rejected {label} and preserved all inputs", flush=True)

    phase_two = ("ValidationTagMismatch", "FailedUnexpectedly")
    submit("wrong-signer", seller, seller, recipient, DEPOSIT, validity_bounds(), phase_two)
    submit("unlisted-witness", None, buyer, recipient, DEPOSIT, validity_bounds(), phase_two)
    submit("missing-witness", buyer, None, recipient, DEPOSIT, validity_bounds(), ("MissingVKeyWitnesses",))
    submit("wrong-recipient", buyer, buyer, other, DEPOSIT, validity_bounds(), phase_two)
    submit("short-payout", buyer, buyer, recipient, DEPOSIT - 1_000_000, validity_bounds(), phase_two)
    submit("unbounded-interval", buyer, buyer, recipient, DEPOSIT, [], phase_two)
    spend_id = submit("valid", buyer, buyer, recipient, DEPOSIT, validity_bounds())
    payout = wait_for_output(spend_id + "#0")
    if payout["address"] != recipient["address"] or payout["value"] != {"lovelace": DEPOSIT}:
        raise RuntimeError("escrow payout differs from full agreed value or recipient")
    if query_utxos(*all_inputs) != {collateral: original[collateral]}:
        raise RuntimeError("confirmed spend must consume every ordinary input and preserve collateral")
    print(f"Escrow action {action} consumed {len(funding_refs)} key funding inputs", flush=True)
    print(f"Confirmed native escrow action {action} consumed {locked} and paid {spend_id}#0", flush=True)


if __name__ == "__main__":
    work, script, funder, funding_key = sys.argv[1:]
    work = Path(work)
    work.mkdir()
    buyer, seller = identity(work, "buyer"), identity(work, "seller")
    for action, name in enumerate(("release", "refund")):
        check_action(work / name, Path(script), funder, Path(funding_key), buyer, seller, action)
