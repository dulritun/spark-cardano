# SPDX-License-Identifier: Apache-2.0
# File: signed_minimum_payout.py
# Abstract: Exercise an indexed payout to a designated key with signed
#   transactions on the disposable Conway network.

import hashlib
import json
import os
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tests/m2/testnet"))
from escrow import identity
from spend import cli, query_utxos, sign, tx_id, wait_for_output


def check(work, script, wallet, key):
    if os.environ.get("CARDANO_NODE_NETWORK_ID") != "42":
        raise ValueError("this fixture uses disposable network magic 42")
    work.mkdir()
    payee = identity(work, "payee")
    contract = cli("address", "build", "--payment-script-file", script).stdout.strip()
    datum = {"bytes": payee["hash"]}
    datum_file = work / "datum.json"
    datum_file.write_text(json.dumps(datum))
    funding = next(ref for ref, out in query_utxos("--address", wallet).items()
                   if set(out["value"]) == {"lovelace"} and out["value"]["lovelace"] > 25_000_000)
    setup = work / "lock.body"
    cli("conway", "transaction", "build", "--tx-in", funding,
        "--tx-out", f"{contract}+15000000", "--tx-out-inline-datum-file", datum_file,
        "--tx-out", f"{wallet}+6000000", "--change-address", wallet, "--out-file", setup)
    lock = sign(setup, key)
    cli("conway", "transaction", "submit", "--tx-file", lock)
    setup_id = tx_id(lock)
    locked, collateral = setup_id + "#0", setup_id + "#1"
    wait_for_output(collateral)
    filters = ("--tx-in", locked, "--tx-in", collateral)
    original = query_utxos(*filters)
    assert original[locked]["address"] == contract and original[locked]["inlineDatum"] == datum
    assert original[locked]["value"] == {"lovelace": 15_000_000}
    assert original[collateral]["address"] == wallet and original[collateral]["value"] == {"lovelace": 6_000_000}
    protocol = work / "protocol.json"
    cli("conway", "query", "protocol-parameters", "--out-file", protocol)

    def spend(label, index, address, amount):
        # Keep the total and fee constant. Output zero pays the correct key
        # even when the selected output one is short or has a different payee.
        redeemer = work / (label + ".json")
        redeemer.write_text(json.dumps({"int": index}))
        body = work / (label + ".body")
        cli("conway", "transaction", "build-raw", "--script-valid", "--tx-in", locked,
            "--tx-in-script-file", script, "--tx-in-inline-datum-present",
            "--tx-in-redeemer-file", redeemer, "--tx-in-execution-units", "(1000000000,1500000)",
            "--tx-in-collateral", collateral, "--tx-out", f"{payee['address']}+{14_000_000 - amount}",
            "--tx-out", f"{address}+{amount}", "--fee", "1000000",
            "--protocol-params-file", protocol, "--out-file", body)
        return sign(body, key)

    negatives = [
        ("short-with-rich-sibling", 1, payee["address"], 4_999_999),
        ("wrong-recipient", 1, wallet, 5_000_000),
        ("script-credential", 1, contract, 5_000_000),
        ("negative-index", -1, payee["address"], 5_000_000),
        ("missing-index", 3, payee["address"], 5_000_000),
    ]
    for label, index, address, amount in negatives:
        trial = spend(label, index, address, amount)
        result = cli("conway", "transaction", "submit", "--tx-file", trial, check=False)
        diagnostic = result.stdout + result.stderr
        if (not result.returncode or "ValidationTagMismatch" not in diagnostic
                or "FailedUnexpectedly" not in diagnostic or "overspending" in diagnostic.lower()):
            raise RuntimeError(f"{label}: expected phase-2 rejection, got {diagnostic}")
        assert query_utxos(*filters) == original

    accepted = spend("accepted", 1, payee["address"], 5_000_000)
    cli("conway", "transaction", "submit", "--tx-file", accepted)
    txid = tx_id(accepted)
    for index, amount in enumerate((9_000_000, 5_000_000)):
        output = wait_for_output(f"{txid}#{index}")
        assert output["value"] == {"lovelace": amount} and output["address"] == payee["address"]
    assert query_utxos(*filters) == {collateral: original[collateral]}
    report = dict(scriptHash=cli("hash", "script", "--script-file", script).stdout.strip(),
                  scriptBytesSha256=hashlib.sha256(bytes.fromhex(json.loads(script.read_bytes())["cborHex"])).hexdigest(),
                  setup=setup_id, txid=txid, spent=locked, payee=payee["hash"], acceptedIndex=1,
                  acceptedLovelace=5_000_000, rejected=[row[0] for row in negatives], collateralIntact=True)
    print("Minimum payout verification " + json.dumps(report), flush=True)


if __name__ == "__main__":
    check(Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3], Path(sys.argv[4]))
