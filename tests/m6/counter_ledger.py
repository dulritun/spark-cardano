# SPDX-License-Identifier: Apache-2.0
# File: counter_ledger.py
# Abstract: Evaluate the counter's public transitions, terminal close and
#   rejected changes of value, address, datum or number of continuing outputs.

from dataclasses import asdict, dataclass, replace
import json
from pathlib import Path
import shutil
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tests/m2/oracle"))
from evaluate import HISTORY_SHA, KEY_ADDRESS, PROFILE_SHA, checked, fixture, run, save


@dataclass(frozen=True)
class Transition:
    current: int = 0
    action: int = 1
    inline: str = "integer"
    next_state: int = 1
    quantity: int = 1
    amount: int = 5_000_000
    continuing: int = 1
    script_inputs: int = 1
    source_staked: bool = False
    destination_staked: bool = False


def fixtures():
    initial = Transition()
    return [
        ("first increment", True, initial),
        ("second increment", True, replace(initial, current=1, action=2, next_state=2)),
        ("third increment", True, replace(initial, current=2, action=3, next_state=3)),
        ("terminal close", True, replace(initial, current=3, action=0, continuing=0)),
        ("premature close", False, replace(initial, action=0, continuing=0)),
        ("negative state", False, replace(initial, current=-1, action=0, next_state=0)),
        ("skip a state", False, replace(initial, action=2, next_state=2)),
        ("wrong output state", False, replace(initial, next_state=2)),
        ("terminal increment", False, replace(initial, current=3, action=4, next_state=4)),
        ("wrong datum type", False, replace(initial, inline="bytes")),
        ("hashed datum", False, replace(initial, inline="hash")),
        ("missing datum", False, replace(initial, inline="none")),
        ("short lovelace", False, replace(initial, amount=4_000_000)),
        ("missing asset", False, replace(initial, quantity=0)),
        ("no continuation", False, replace(initial, continuing=0)),
        ("extra continuation", False, replace(initial, continuing=2)),
        ("two script inputs", False, replace(initial, script_inputs=2)),
        ("different output stake credential", False, replace(initial, destination_staked=True)),
        ("staked input and output", False, replace(initial, source_staked=True, destination_staked=True)),
    ]


def ledger_cases(envelope, work):
    cli = Path(shutil.which("cardano-cli") or "")
    if not cli.is_file() or not checked(cli, "--version").startswith("cardano-cli 11.7.0.0 - "):
        raise ValueError("use the pinned Cardano CLI")
    protocol = fixture(cli.parent, "spc-conway-protocol.json", PROFILE_SHA)
    history = fixture(cli.parent, "spc-conway-era-history.json", HISTORY_SHA)
    limit = json.loads(protocol.read_bytes())["maxTxExecutionUnits"]
    units = f"({limit['steps']},{limit['memory']})"
    script_hash = checked(cli, "hash", "script", "--script-file", envelope)
    base = [cli, "address", "build", "--payment-script-file", envelope, "--testnet-magic", "2"]
    enterprise = checked(*base)
    staked = checked(*base, "--stake-key-hash", "33" * 28)
    asset = "77" * 28
    for label, expected, case in fixtures():
        datum = {"int": case.current}
        datum_hash = checked(cli, "conway", "transaction", "hash-script-data", "--script-data-file",
                             save(work / "current.json", datum))
        funds = "00" * 32 + "#0"
        pool = {funds: {"address": KEY_ADDRESS, "value": {"lovelace": 15_000_000}}}
        argv = [cli, "conway", "transaction", "build-raw", "--tx-in", funds]
        for i in range(case.script_inputs):
            ref = f"{i+1:02x}" * 32 + "#0"
            pool[ref] = {"address": staked if case.source_staked else enterprise,
                         "value": {"lovelace": 5_000_000, asset: {"01": 1}},
                         "inlineDatum": datum, "inlineDatumhash": datum_hash}
            argv += ["--tx-in", ref, "--tx-in-script-file", envelope, "--tx-in-inline-datum-present",
                     "--tx-in-redeemer-value", str(case.action), "--tx-in-execution-units", units]
        balance = 15_000_000 + case.script_inputs * 5_000_000 - 200_000
        tokens = case.script_inputs
        destination = staked if case.destination_staked else enterprise
        for i in range(case.continuing):
            amount = case.amount if i == 0 else 2_000_000
            quantity = case.quantity if i == 0 else 0
            value = f"{destination}+{amount}" + (f"+{quantity} {asset}.01" if quantity else "")
            argv += ["--tx-out", value]
            if case.inline != "none":
                field = {"bytes": "01"} if case.inline == "bytes" else {"int": case.next_state}
                flag = "--tx-out-datum-hash-file" if case.inline == "hash" else "--tx-out-inline-datum-file"
                argv += [flag, save(work / "next.json", field)]
            balance -= amount
            tokens -= quantity
        change = f"{KEY_ADDRESS}+{balance}" + (f"+{tokens} {asset}.01" if tokens else "")
        body = work / "unsigned.tx"
        checked(*argv, "--tx-out", change, "--fee", "200000", "--protocol-params-file", protocol, "--out-file", body)
        res = run(cli, "conway", "transaction", "calculate-plutus-script-cost", "offline",
                  "--start-time-posix", "1666656000", "--era-history-file", history, "--protocol-params-file",
                  protocol, "--utxo-file", save(work / "utxo.json", pool), "--tx-file", body)
        if res.returncode:
            if (not all(t in res.stderr for t in ("ScriptWitnessIndexTxIn", script_hash, "PlutusV3",
                                                  f"Protocol version: Version {json.loads(protocol.read_bytes())['protocolVersion']['major']}", "Script evaluation error:"))
                    or "overspending" in res.stderr.lower()):
                raise ValueError(f"{label}: {res.stderr}")
            detail = res.stderr.split("Script evaluation error: ", 1)[1].split("Script base64", 1)[0].strip()
            actual = {"result": "rejected", "reason": "evaluation", "detail": detail}
        else:
            costs = json.loads(res.stdout)
            if len(costs) != case.script_inputs or any(c["scriptHash"] != script_hash for c in costs):
                raise ValueError(f"{label}: unexpected script witness")
            actual = {"result": "accepted", "executionUnits": [c["executionUnits"] for c in costs]}
        yield {"case": label, "expected": "accepted" if expected else "rejected",
               "transaction": asdict(case), "actual": actual}


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="spc-counter-") as directory:
        work = Path(directory)
        sys.path.insert(0, str(ROOT / "tests/m2"))
        from uplc_tools import run as invoke
        invoke(work, "gnatmake", "-q", "-gnat2022", "-gnata", "-I" + str(ROOT / "library"),
               "-I" + str(ROOT / "examples/counter"), ROOT / "tests/m6/native_counter_driver.adb")
        invoke(work, work / "native_counter_driver")
        envelope = work / "counter.plutus"
        checked(ROOT / "scripts/spc", "build", ROOT / "examples/counter/counter.gpr", "--entry",
                "Advance_Counter", "--target", "plutus-v3-spending", "-o", envelope)
        for case in ledger_cases(envelope, work):
            if case["expected"] != case["actual"]["result"]:
                raise ValueError(case)
        print(f"{len(fixtures())} counter ledger cases passed.")
