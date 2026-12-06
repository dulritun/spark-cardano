# SPDX-License-Identifier: Apache-2.0
# File: signed_counter.py
# Abstract: Confirm a complete public counter lifecycle on a disposable node
#   and verify invalid transitions preserve the state input and collateral.

import json
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tests/m2/testnet"))
from spend import cli, query_utxos, sign, tx_id, wait_for_output

DEPOSIT = 5_000_000


def run(work, address, key):
    work.mkdir()
    script = work / "counter.plutus"
    subprocess.run([ROOT / "scripts/spc", "build", ROOT / "examples/counter/counter.gpr", "--entry",
                    "Advance_Counter", "--target", "plutus-v3-spending", "-o", script], check=True)
    policy = cli("hash", "script", "--script-file", script).stdout.strip()
    contract = cli("address", "build", "--payment-script-file", script).stdout.strip()
    funds = query_utxos("--address", address)
    source = max((ref for ref in funds if set(funds[ref]["value"]) == {"lovelace"}),
                 key=lambda ref: funds[ref]["value"]["lovelace"])
    lock = work / "lock.body"
    cli("conway", "transaction", "build", "--tx-in", source,
        "--tx-out", f"{contract}+{DEPOSIT}", "--tx-out-inline-datum-value", "0",
        "--tx-out", f"{address}+5000000", "--change-address", address, "--out-file", lock)
    signed = sign(lock, key)
    cli("conway", "transaction", "submit", "--tx-file", signed)
    locked = tx_id(signed)
    state, coll, funding = [locked + "#" + str(i) for i in range(3)]
    reserve = wait_for_output(coll)
    stages = []
    for current in range(4):
        action = current + 1 if current != 3 else 0
        before = wait_for_output(state)
        if before["inlineDatum"] != {"int": current} or before["value"] != {"lovelace": DEPOSIT}:
            raise RuntimeError("incorrect counter state or value")
        body = work / f"step-{current}.body"
        def build(rd, dest, new_state, amount):
            output = ["--tx-out", f"{dest}+{amount}"]
            if dest == contract:
                output += ["--tx-out-inline-datum-value", str(new_state)]
            return cli("conway", "transaction", "build", "--tx-in", state,
                       "--tx-in-script-file", script, "--tx-in-inline-datum-present", "--tx-in-redeemer-value", str(rd),
                       "--tx-in", funding, "--tx-in-collateral", coll, *output, "--change-address", address,
                       "--out-file", body, check=False)
        def rejected(result):
            if not result.returncode or "execution" not in (result.stdout + result.stderr).lower():
                raise RuntimeError(f"counter negative did not reach the evaluator: {result.stderr}")
            if query_utxos("--tx-in", state, "--tx-in", coll) != {state: before, coll: reserve}:
                raise RuntimeError("counter negative changed state or collateral")
        dest = contract if current < 3 else address
        rejected(build(action + 1, dest, action, DEPOSIT))
        if current < 3:
            rejected(build(action, address, action, DEPOSIT))
            rejected(build(action, contract, action + 1, DEPOSIT))
            rejected(build(action, contract, action, DEPOSIT - 1))
        accepted = build(action, dest, action, DEPOSIT)
        if accepted.returncode:
            raise RuntimeError(f"valid counter action failed: {accepted.stderr}")
        signed = sign(body, key)
        cli("conway", "transaction", "submit", "--tx-file", signed)
        tid = tx_id(signed)
        out = wait_for_output(tid + "#0")
        if out["address"] != dest or out["value"] != {"lovelace": DEPOSIT} or query_utxos("--tx-in", state):
            raise RuntimeError("counter input or output failed settlement verification")
        if query_utxos("--tx-in", coll) != {coll: reserve}:
            raise RuntimeError("counter collateral changed")
        stages.append({"state": current, "redeemer": action, "txid": tid})
        state, funding = tid + "#0", tid + "#1"
    print("Counter verification " + json.dumps({"scriptHash": policy, "lock": locked, "steps": stages}), flush=True)


if __name__ == "__main__":
    run(Path(sys.argv[1]), sys.argv[2], Path(sys.argv[3]))
