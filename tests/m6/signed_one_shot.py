# SPDX-License-Identifier: Apache-2.0
# File: signed_one_shot.py
# Abstract: Mint once from a designated output on a disposable Conway node,
#   checking sibling inputs, reference inputs, replay and collateral.

import json
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tests/m2/testnet"))
from spend import cli, query_utxos, sign, tx_id, wait_for_output

TOKEN = "535043"


def run_test(work, address, funding_key):
    work.mkdir()
    source = next(ref for ref, out in query_utxos("--address", address).items()
                  if set(out["value"]) == {"lovelace"} and out["value"]["lovelace"] > 32_000_000)
    setup = work / "setup.body"
    cli("conway", "transaction", "build", "--tx-in", source,
        "--tx-out", f"{address}+10000000", "--tx-out", f"{address}+10000000",
        "--tx-out", f"{address}+6000000", "--change-address", address, "--out-file", setup)
    signed = sign(setup, funding_key)
    cli("conway", "transaction", "submit", "--tx-file", signed)
    setup_id = tx_id(signed)
    seed, sibling, collateral = (f"{setup_id}#{i}" for i in range(3))
    wait_for_output(collateral)
    select = ("--tx-in", seed, "--tx-in", sibling, "--tx-in", collateral)
    original = query_utxos(*select)
    assert all(original[ref]["address"] == address and original[ref]["value"] == {"lovelace": value}
               for ref, value in [(seed, 10_000_000), (sibling, 10_000_000), (collateral, 6_000_000)])
    script = work / "one-shot.plutus"
    subprocess.run([ROOT / "scripts/spc", "build", ROOT / "examples/minting/minting.gpr",
                    "--entry", "One_Shot", "--target", "plutus-v3-minting",
                    "--param-output-reference", seed, "--param-data-bytes", TOKEN, "-o", script], check=True)
    policy = cli("hash", "script", "--script-file", script).stdout.strip()
    protocol = work / "protocol.json"
    cli("conway", "query", "protocol-parameters", "--out-file", protocol)

    def build(label, ref, quantity=1, action=0, reference=False, extra_input=None):
        body = work / (label + ".body")
        tokens = f"{quantity} {policy}.{TOKEN}"
        read_only = ["--read-only-tx-in-reference", seed] if reference else []
        inputs = ["--tx-in", ref]
        lovelace = 9_000_000
        if extra_input:
            inputs += ["--tx-in", extra_input]
            lovelace += original[extra_input]["value"]["lovelace"]
        cli("conway", "transaction", "build-raw", "--script-valid", *inputs, *read_only,
            "--tx-in-collateral", collateral, "--mint", tokens, "--mint-script-file", script,
            "--mint-redeemer-value", str(action), "--mint-execution-units", "(1000000000,1500000)",
            "--tx-out", f"{address}+{lovelace}+{tokens}", "--fee", "1000000",
            "--protocol-params-file", protocol, "--out-file", body)
        return sign(body, funding_key)

    for label, signed_bad in [
        ("sibling", build("sibling", sibling)),
        ("reference-only", build("reference-only", sibling, reference=True)),
        ("quantity", build("quantity", seed, quantity=2)),
        ("redeemer", build("redeemer", seed, action=1)),
    ]:
        result = cli("conway", "transaction", "submit", "--tx-file", signed_bad, check=False)
        diagnostic = result.stdout + result.stderr
        if (result.returncode == 0 or "ValidationTagMismatch" not in diagnostic
                or "FailedUnexpectedly" not in diagnostic or "overspending" in diagnostic.lower()):
            raise RuntimeError(f"{label}: expected the minting validator to reject: {diagnostic}")
        if query_utxos(*select) != original:
            raise RuntimeError(f"{label} changed a funding or collateral output")

    accepted = build("accepted", seed)
    cli("conway", "transaction", "submit", "--tx-file", accepted)
    mint_id = tx_id(accepted)
    minted = wait_for_output(mint_id + "#0")
    assert minted["address"] == address and minted["value"] == {"lovelace": 9_000_000, policy: {TOKEN: 1}}
    assert query_utxos(*select) == {ref: original[ref] for ref in (sibling, collateral)}
    # Attempt a distinct second issuance, with a fresh sibling input as well
    # as the spent seed. This reaches the ledger's missing-input check.
    second = build("replay", seed, extra_input=sibling)
    assert tx_id(second) != mint_id
    replay = cli("conway", "transaction", "submit", "--tx-file", second, check=False)
    if replay.returncode == 0 or "BadInputsUTxO" not in replay.stdout + replay.stderr:
        raise RuntimeError(f"expected the spent seed to prevent replay: {replay.stderr}")
    assert query_utxos(*select) == {ref: original[ref] for ref in (sibling, collateral)}
    print("One-shot verification " + json.dumps(dict(seed=seed, policyId=policy, txid=mint_id,
          token=TOKEN, quantity=1, rejected=["sibling", "reference-only", "quantity", "redeemer", "replay"],
          siblingAndCollateralIntact=True)), flush=True)


if __name__ == "__main__":
    run_test(Path(sys.argv[1]), sys.argv[2], Path(sys.argv[3]))
