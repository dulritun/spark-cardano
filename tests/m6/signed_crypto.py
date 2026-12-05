# SPDX-License-Identifier: Apache-2.0
# File: signed_crypto.py
# Abstract: Lock and spend four compiled crypto validators on the disposable
#   Conway network and check that each wrong witness preserves every input.

import json
import os
from pathlib import Path
import subprocess
import sys
from typing import NamedTuple

from crypto_ledger import ENTRIES, PROJECT, ROOT, vectors

sys.path.insert(0, str(ROOT / "tests/m2/testnet"))
from spend import cli, query_utxos, sign, tx_id, wait_for_output

DEPOSIT = 3_000_000
RESERVE = 5_000_000
FEE = 1_000_000


class Contract(NamedTuple):
    script: Path
    address: str
    digest: str
    datum: dict
    good: Path
    bad: Path


def data_file(work, label, data):
    path = work / (label + ".json")
    path.write_text(json.dumps(data), encoding="ascii")
    return path


def witness_data(entry):
    cases = {name: (datum, redeemer) for name, _, datum, redeemer, _ in vectors(entry)}
    if entry == "Check_Signature":
        datum, good = cases["RFC 8032 SHA(abc)"]
        _, bad = cases["invalid signature"]
    else:
        datum, good = cases["3 bytes, matching=True"]
        _, bad = cases["0 bytes, matching=True"]
    return datum, good, bad


def run(work, address, key):
    if os.environ.get("CARDANO_NODE_NETWORK_ID") != "42":
        raise ValueError("signed_crypto requires the disposable magic-42 network")
    work.mkdir()
    funds = query_utxos("--address", address)
    funding = next((ref for ref, out in sorted(funds.items())
                    if set(out["value"]) == {"lovelace"}
                    and out["value"]["lovelace"] >= len(ENTRIES) * DEPOSIT + RESERVE + FEE), None)
    if funding is None:
        raise RuntimeError("test wallet needs an ADA-only input to cover all deposits, collateral and fee")
    lock_outputs = []
    contracts = {}
    for entry in ENTRIES:
        script = work / (entry + ".plutus")
        subprocess.run([ROOT / "scripts/spc", "build", PROJECT, "--entry", entry, "--target",
                        "plutus-v3-spending", "-o", script], check=True)
        dest = cli("address", "build", "--payment-script-file", script).stdout.strip()
        digest = cli("hash", "script", "--script-file", script).stdout.strip()
        datum, good, bad = witness_data(entry)
        contracts[entry] = Contract(script, dest, digest, datum, data_file(work, entry + "-good", good),
                                    data_file(work, entry + "-bad", bad))
        lock_outputs.extend(["--tx-out", f"{dest}+{DEPOSIT}", "--tx-out-inline-datum-file",
                             data_file(work, entry + "-datum", datum)])
    lock = work / "lock.body"
    cli("conway", "transaction", "build", "--tx-in", funding, *lock_outputs, "--tx-out", f"{address}+{RESERVE}",
        "--change-address", address, "--out-file", lock)
    signed = sign(lock, key)
    cli("conway", "transaction", "submit", "--tx-file", signed)
    lock_id = tx_id(signed)
    refs = {entry: f"{lock_id}#{i}" for i, entry in enumerate(ENTRIES)}
    collateral = f"{lock_id}#{len(ENTRIES)}"
    reserve = wait_for_output(collateral)
    if reserve["address"] != address or reserve["value"] != {"lovelace": RESERVE}:
        raise RuntimeError("unexpected confirmed collateral")
    original = {collateral: reserve}
    for entry, ref in refs.items():
        output = wait_for_output(ref)
        contract = contracts[entry]
        if (output["address"] != contract.address or output["value"] != {"lovelace": DEPOSIT}
                or output.get("inlineDatum") != contract.datum):
            raise RuntimeError(f"unexpected confirmed {entry} lock: {output}")
        original[ref] = output
    filters = [part for ref in original for part in ("--tx-in", ref)]
    protocol = work / "protocol.json"
    cli("conway", "query", "protocol-parameters", "--out-file", protocol)
    payout = len(ENTRIES) * DEPOSIT - FEE

    def spend(invalid_entry=None):
        witnesses = []
        for entry, ref in refs.items():
            contract = contracts[entry]
            redeemer = contract.bad if invalid_entry == entry else contract.good
            witnesses.extend(["--tx-in", ref, "--tx-in-script-file", contract.script, "--tx-in-inline-datum-present",
                              "--tx-in-redeemer-file", redeemer,
                              "--tx-in-execution-units", "(1000000000,1500000)"])
        body = work / f"{invalid_entry or 'accepted'}.body"
        cli("conway", "transaction", "build-raw", "--script-valid", *witnesses, "--tx-in-collateral", collateral,
            "--tx-out", f"{address}+{payout}", "--fee", str(FEE), "--protocol-params-file", protocol,
            "--out-file", body)
        return sign(body, key)

    rejected = {}
    for entry in ENTRIES:
        invalid = spend(entry)
        result = cli("conway", "transaction", "submit", "--tx-file", invalid, check=False)
        diagnostic = result.stdout + result.stderr
        if (not result.returncode or "ValidationTagMismatch" not in diagnostic
                or "FailedUnexpectedly" not in diagnostic or "overspend" in diagnostic.lower()
                or "exhausted" in diagnostic.lower()):
            raise RuntimeError(f"{entry} did not fail as a phase-2 predicate: {diagnostic}")
        if query_utxos(*filters) != original:
            raise RuntimeError(f"rejecting {entry} changed a locked input or collateral")
        rejected[entry] = tx_id(invalid)

    accepted = spend()
    cli("conway", "transaction", "submit", "--tx-file", accepted)
    spend_id = tx_id(accepted)
    output = wait_for_output(spend_id + "#0")
    if (output["address"] != address or output["value"] != {"lovelace": payout}
            or query_utxos(*filters) != {collateral: reserve}):
        raise RuntimeError("accepted batch did not settle every deposit and preserve collateral")
    print("Crypto verification " + json.dumps({"lock": lock_id, "spend": spend_id, "rejected": rejected,
          "scriptHashes": {entry: contracts[entry].digest for entry in ENTRIES}}), flush=True)


if __name__ == "__main__":
    run(Path(sys.argv[1]), sys.argv[2], Path(sys.argv[3]))
