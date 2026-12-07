# SPDX-License-Identifier: Apache-2.0
# File: signed_minimum_input.py
# Abstract: Exercise a five-ada threshold on signed disposable Conway spends
#   and check that an adjacent output cannot subsidize an underfunded input.

import hashlib
import json
import os
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tests/m2/testnet"))
from spend import cli, query_utxos, sign, tx_id, wait_for_output


def check(work, script, wallet, key):
    if os.environ.get("CARDANO_NODE_NETWORK_ID") != "42":
        raise ValueError("boundary locks require the disposable magic-42 network")
    work.mkdir()
    script_address = cli("address", "build", "--payment-script-file", script).stdout.strip()
    funding = next(ref for ref, out in query_utxos("--address", wallet).items()
                   if set(out["value"]) == {"lovelace"} and out["value"]["lovelace"] > 35_000_000)
    setup = work / "setup.body"
    amounts = [5_000_000, 4_999_999, 9_000_000, 6_000_000]
    cli("conway", "transaction", "build", "--tx-in", funding,
        "--tx-out", f"{script_address}+{amounts[0]}", "--tx-out-inline-datum-value", "0",
        "--tx-out", f"{script_address}+{amounts[1]}", "--tx-out-inline-datum-value", "0",
        "--tx-out", f"{wallet}+{amounts[2]}", "--tx-out", f"{wallet}+{amounts[3]}",
        "--change-address", wallet, "--out-file", setup)
    signed = sign(setup, key)
    cli("conway", "transaction", "submit", "--tx-file", signed)
    setup_id = tx_id(signed)
    refs = [f"{setup_id}#{i}" for i in range(4)]
    exact, short, sibling, collateral = refs
    wait_for_output(collateral)
    filters = [arg for ref in refs for arg in ("--tx-in", ref)]
    original = query_utxos(*filters)
    for i, ref in enumerate(refs):
        assert original[ref]["value"] == {"lovelace": amounts[i]}
        assert original[ref]["address"] == (script_address if i < 2 else wallet)
        if i < 2:
            assert original[ref]["inlineDatum"] == {"int": 0}
    protocol = work / "protocol.json"
    cli("conway", "query", "protocol-parameters", "--out-file", protocol)

    def spend(label, index, redeemer, reference_only=False):
        rich_flag = "--read-only-tx-in-reference" if reference_only else "--tx-in"
        payout = amounts[index] - 1_000_000 + (0 if reference_only else amounts[2])
        body = work / (label + ".body")
        cli("conway", "transaction", "build-raw", "--script-valid", "--tx-in", refs[index],
            "--tx-in-script-file", script, "--tx-in-inline-datum-present",
            "--tx-in-redeemer-value", str(redeemer), "--tx-in-execution-units", "(1000000000,1500000)",
            rich_flag, sibling, "--tx-in-collateral", collateral, "--tx-out", f"{wallet}+{payout}",
            "--fee", "1000000", "--protocol-params-file", protocol, "--out-file", body)
        return sign(body, key)

    negatives = [("short-with-rich-sibling", 1, 0, False), ("rich-reference-only", 1, 0, True),
                 ("wrong-redeemer", 0, 1, False)]
    for label, index, redeemer, read_only in negatives:
        trial = spend(label, index, redeemer, read_only)
        result = cli("conway", "transaction", "submit", "--tx-file", trial, check=False)
        diagnostic = result.stdout + result.stderr
        if (not result.returncode or "ValidationTagMismatch" not in diagnostic
                or "FailedUnexpectedly" not in diagnostic or "overspending" in diagnostic.lower()):
            raise RuntimeError(f"{label}: expected a script rejection, got {diagnostic}")
        assert query_utxos(*filters) == original
    accepted = spend("exact-boundary", 0, 0)
    cli("conway", "transaction", "submit", "--tx-file", accepted)
    txid = tx_id(accepted)
    payout = wait_for_output(txid + "#0")
    assert payout["value"] == {"lovelace": amounts[0] + amounts[2] - 1_000_000} and payout["address"] == wallet
    assert query_utxos(*filters) == {ref: original[ref] for ref in (short, collateral)}
    report = dict(scriptHash=cli("hash", "script", "--script-file", script).stdout.strip(),
                  scriptBytesSha256=hashlib.sha256(bytes.fromhex(json.loads(script.read_bytes())["cborHex"])).hexdigest(),
                  setup=setup_id, txid=txid, spent=exact, acceptedLovelace=amounts[0],
                  shortLovelace=amounts[1], siblingLovelace=amounts[2],
                  rejected=[case[0] for case in negatives], collateralIntact=True)
    print("Minimum input verification " + json.dumps(report), flush=True)


if __name__ == "__main__":
    check(Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3], Path(sys.argv[4]))
