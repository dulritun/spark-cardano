# SPDX-License-Identifier: Apache-2.0
# File: collection_check.py
# Abstract: Exercise the native integer fold and the compiled spending script
#   on signed quantities, large totals and malformed Plutus Data.

from pathlib import Path
import subprocess
import sys
import tempfile
from types import SimpleNamespace

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tests/m2/oracle"))
from evaluate import evaluate


def quantities(*numbers):
    return {"list": [{"int": n} for n in numbers]}


def check(work):
    project = ROOT / "examples/collections"
    native = work / "native_sum_driver"
    subprocess.run(["gnatmake", "-q", "-gnat2022", "-gnata", "-gnato11", "-I" + str(ROOT / "library"),
                    "-I" + str(project), "-I" + str(ROOT / "examples/transitions"), ROOT / "tests/m7/native_sum_driver.adb", "-o", native],
                   cwd=work, check=True)
    subprocess.run([native], cwd=work, check=True)
    script = work / "quantities.plutus"
    subprocess.run([ROOT / "scripts/spc", "build", project / "collections.gpr", "--entry", "Sum_Quantities",
                    "--target", "plutus-v3-spending", "-o", script], check=True)
    large = 2**96
    cases = [
        ("empty", quantities(), {"int": 0}, True),
        ("mixed signs", quantities(12, -8, 3), {"int": 7}, True),
        ("negative total", quantities(-4, 2), {"int": -2}, True),
        ("large total", quantities(large, large), {"int": 2 * large}, True),
        ("large intermediate", quantities(large, -large, 3), {"int": 3}, True),
        ("longer list", quantities(*range(64)), {"int": 2016}, True),
        ("wrong total", quantities(12, -8, 3), {"int": 6}, False),
        ("empty map", {"map": []}, {"int": 0}, False),
        ("constructor", {"constructor": 0, "fields": []}, {"int": 0}, False),
        ("scalar datum", {"int": 3}, {"int": 3}, False),
        ("malformed tail", {"list": [{"int": 7}, {"bytes": "01"}]}, {"int": 7}, False),
        ("nested list", {"list": [quantities(7)]}, {"int": 7}, False),
        ("malformed redeemer", quantities(), {"list": []}, False),
    ]
    evaluate_cases(work, script, cases)
    subprocess.run([ROOT / "scripts/spc", "build", project / "collections.gpr", "--entry", "Order_Quantities",
                    "--target", "plutus-v3-spending", "-o", script], check=True)
    evaluate_cases(work, script, [
        ("seed", quantities(), {"int": 2}, True),
        ("ordered", quantities(1, 2, -3), {"int": 66}, True),
        ("reversed", quantities(-3, 2, 1), {"int": 34}, True),
        ("wrong order", quantities(1, 2, -3), {"int": 34}, False),
        ("large accumulator", quantities(large, 1), {"int": 19 + 3 * large}, True),
        ("non-list", {"map": []}, {"int": 2}, False),
        ("bad element", {"list": [{"int": 1}, {"bytes": "01"}]}, {"int": 7}, False),
        ("bad redeemer", quantities(), {"list": []}, False),
    ])

    subprocess.run([ROOT / "scripts/spc", "build", project / "collections.gpr", "--entry", "Score_Range",
                    "--target", "plutus-v3-spending", "-o", script], check=True)
    # Independently compute the closed-form weighted sum at the policy boundary.
    boundary = 2 * 3**64 + sum(i * 3**(63-i) for i in range(64))
    evaluate_cases(work, script, [
        ("empty range", quantities(5, -9), {"int": 2}, True),
        ("negative to positive", quantities(-1, 1), {"int": 46}, True),
        ("single arbitrary-precision index", quantities(large, large), {"int": 6 + large}, True),
        ("two large indices", quantities(large, large + 1), {"int": 19 + 4 * large}, True),
        ("inclusive bound", quantities(0, 63), {"int": boundary}, True),
        ("first excluded size", quantities(0, 64), {"int": boundary * 3 + 64}, False),
        ("large range", quantities(-large, large), {"int": 2}, False),
        ("wrong order", quantities(-1, 1), {"int": 62}, False),
        ("malformed endpoint", {"list": [{"int": 1}, {"bytes": "ab"}]}, {"int": 2}, False),
        ("missing endpoint", quantities(0), {"int": 2}, False),
        ("extra endpoint", quantities(0, -1, 2), {"int": 2}, False),
        ("constructor masquerading as list", {"constructor": 0, "fields": [{"int": 1}, {"int": 0}]},
         {"int": 2}, False),
    ])

    transition_project = ROOT / "examples/transitions/transitions.gpr"
    subprocess.run([ROOT / "scripts/spc", "build", transition_project, "--entry", "Claim_Change",
                    "--target", "plutus-v3-spending", "-o", script], check=True)
    def variant(tag, *fields):
        return {"constructor": tag, "fields": list(fields)}
    active = variant(1, variant(1, {"int": large}))
    evaluate_cases(work, script, [
        ("active positive", active, {"int": large}, True),
        ("redeemer mismatch", active, {"int": large - 1}, False),
        ("inactive", variant(0), {"int": 1}, False),
        ("active without change", variant(1, variant(0)), {"int": 1}, False),
        ("zero change", variant(1, variant(1, {"int": 0})), {"int": 0}, False),
        ("negative change", variant(1, variant(1, {"int": -1})), {"int": -1}, False),
        ("invalid outer tag", variant(2, variant(1, {"int": 1})), {"int": 1}, False),
        ("invalid inner tag", variant(1, variant(2, {"int": 1})), {"int": 1}, False),
        ("missing inner field", variant(1, variant(1)), {"int": 1}, False),
        ("extraneous outer field", variant(0, variant(1, {"int": 1})), {"int": 1}, False),
        ("incorrect inner kind", variant(1, quantities(1)), {"int": 1}, False),
        ("malformed quantity", variant(1, variant(1, {"bytes": "01"})), {"int": 1}, False),
    ])


def evaluate_cases(work, script, cases):
    for label, datum, redeemer, accepts in cases:
        options = SimpleNamespace(envelope=script, purpose="spend", datum=datum, redeemer=redeemer,
                                  steps=None, memory=None)
        outcome = evaluate(options, work)
        if outcome["result"] != ("accepted" if accepts else "rejected"):
            raise ValueError(f"{label}: {outcome}")
        if not accepts and outcome["reason"] != "evaluation":
            raise ValueError(f"{label} failed for the wrong reason: {outcome}")
    print(f"{len(cases)} serialized collection fold decisions passed.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="spc-collection-fold-") as folder:
        check(Path(folder))
