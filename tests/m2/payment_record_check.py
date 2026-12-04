# SPDX-License-Identifier: Apache-2.0
# File: payment_record_check.py
# Abstract: Compare native Ada, raw UPLC and serialized spending decisions for a record datum.

from pathlib import Path
import subprocess
import sys
import tempfile
from types import SimpleNamespace

from context_examples import constr
from oracle.evaluate import evaluate
from payment_cases import AMOUNT, POLICY_CASES, WIRE_CASES, ledger_cases, record

TESTS = Path(__file__).resolve().parent
FIXTURES = TESTS / "fixtures"
PROJECT = TESTS / "contracts.gpr"


def run(work, *args, source=None, check=True):
    p = subprocess.run(args, cwd=work, input=source, capture_output=True, text=True)
    if check and p.returncode:
        raise RuntimeError(f"{args[0]} exited {p.returncode}\n{p.stdout}{p.stderr}")
    return p


def data_term(value):
    if "constructor" in value:
        return constr(value["constructor"], *(data_term(field) for field in value["fields"]))
    if "list" in value:
        return "List [" + ", ".join(map(data_term, value["list"])) + "]"
    if "int" in value:
        return f'I {value["int"]}'
    return "B #" + value["bytes"]


def apply_record(work, program, datum, requested):
    first = work / "datum.uplc"
    second = work / "requested.uplc"
    first.write_text(f"(program 1.0.0 (con data ({data_term(datum)})))", encoding="ascii")
    second.write_text(f"(program 1.0.0 (con integer {requested}))", encoding="ascii")
    applied = run(work, "uplc", "apply", program, first, second, "--of", "textual")
    return run(work, "uplc", "evaluate", "--if", "textual", "--builtin-semantics-variant", "G",
               source=applied.stdout, check=False)


def check(work):
    run(work, "gnatmake", "-q", "-gnat2022", "-gnata", "-gnato11", "-I" + str(FIXTURES),
        TESTS / "native_payment_driver.adb")
    raw = work / "payment.uplc"
    envelope = work / "payment.plutus"
    build = ["spc", "build", PROJECT, "--entry", "Payment_Matches"]
    run(work, *build, "-o", raw)
    run(work, *build, "--target", "plutus-v3-spending", "-o", envelope)
    direct = work / "from-source.plutus"
    run(work, "spc", FIXTURES / "payment_matches.adb", "--target", "plutus-v3-spending", "-o", direct)
    if direct.read_bytes() != envelope.read_bytes():
        raise RuntimeError("source and project builds emitted different spending envelopes")

    for name, amount, deadline, requested, expected in POLICY_CASES:
        native = run(work, work / "native_payment_driver", str(amount), str(deadline), str(requested))
        cek = apply_record(work, raw, record(amount, deadline), requested)
        if (native.stdout.strip() != str(expected).upper() or cek.returncode != 0
                or cek.stdout.strip() != f"(con bool {expected})"):
            raise RuntimeError(f"{name}: GNAT {native.stdout!r}, CEK {cek.stdout!r} {cek.stderr!r}")

    for name, malformed in WIRE_CASES:
        if malformed is not None:
            cek = apply_record(work, raw, malformed, AMOUNT)
            if cek.returncode != 1 or "The machine terminated because of an error" not in cek.stderr:
                raise RuntimeError(f"{name}: expected raw record decoder failure, got {cek.stdout} {cek.stderr}")

    cases = list(ledger_cases())
    for name, datum, redeemer, expected in cases:
        options = SimpleNamespace(envelope=envelope, purpose="spend", datum=datum, redeemer=redeemer,
                                  steps=None, memory=None)
        result = evaluate(options, work)
        actual = result.get("reason", result["result"])
        if actual != ("accepted" if expected else "evaluation"):
            raise RuntimeError(f"{name}: unexpected ledger decision {result}")
    print(f"Payment record passed {len(POLICY_CASES)} native/UPLC comparisons and "
          f"{len(cases)} serialized ledger cases.")


if __name__ == "__main__":
    try:
        with tempfile.TemporaryDirectory(prefix="spc-payment-datum-") as scratch:
            check(Path(scratch))
    except (OSError, ValueError, RuntimeError) as error:
        sys.exit(str(error))
