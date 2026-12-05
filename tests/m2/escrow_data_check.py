# SPDX-License-Identifier: Apache-2.0
# File: escrow_data_check.py
# Abstract: Compare the M4 escrow datum in native Ada, raw UPLC and the Conway ledger evaluator.

from pathlib import Path
import sys
import tempfile
from types import SimpleNamespace

from escrow_data_cases import POLICY_CASES, datum, ledger_cases
from oracle.evaluate import evaluate
from payment_record_check import apply_record
from uplc_tools import run

TESTS = Path(__file__).resolve().parent
FIXTURES = TESTS / "fixtures"


def check(work):
    run(work, "gnatmake", "-q", "-gnat2022", "-gnata", "-gnato11", "-I" + str(FIXTURES),
        TESTS / "native_escrow_data_driver.adb")
    raw, envelope = work / "escrow.uplc", work / "escrow.plutus"
    build = ["spc", "build", TESTS / "contracts.gpr", "--entry", "Escrow_Data_Matches"]
    run(work, *build, "-o", raw)
    run(work, *build, "--target", "plutus-v3-spending", "-o", envelope)
    direct = work / "from-source.plutus"
    run(work, "spc", FIXTURES / "escrow_data_matches.adb", "--target", "plutus-v3-spending", "-o", direct)
    if envelope.read_bytes() != direct.read_bytes():
        raise RuntimeError("direct and project builds differ")
    for name, buyer, seller, deadline, kind, minimum, action, expected in POLICY_CASES:
        native = run(work, work / "native_escrow_data_driver", buyer, seller, str(deadline), str(kind),
                     "none" if minimum is None else str(minimum), str(action))
        cek = apply_record(work, raw, datum(buyer, seller, deadline, kind, minimum), action)
        if (native.stdout.strip() != str(expected).upper() or cek.returncode
                or cek.stdout.strip() != f"(con bool {expected})"):
            raise RuntimeError(f"{name}: expected {expected}; native {native.stdout}, CEK {cek}")
    cases = list(ledger_cases())
    for name, purpose, inline, action, expected in cases:
        options = SimpleNamespace(envelope=envelope, purpose=purpose, datum=inline, redeemer=action,
                                  steps=None, memory=None)
        result = evaluate(options, work)
        if result.get("reason", result["result"]) != ("accepted" if expected else "evaluation"):
            raise RuntimeError(f"{name}: unexpected ledger result {result}")
    print(f"Escrow data passed {len(POLICY_CASES)} native Ada/UPLC comparisons and {len(cases)} ledger cases.")


if __name__ == "__main__":
    try:
        with tempfile.TemporaryDirectory(prefix="spc-escrow-data-") as directory:
            check(Path(directory))
    except (OSError, ValueError, RuntimeError) as error:
        sys.exit(str(error))
