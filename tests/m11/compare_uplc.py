# SPDX-License-Identifier: Apache-2.0
# File: compare_uplc.py
# Abstract: Replay the exported native corpus against the pinned improve.blue baseline.

import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile

program = Path(sys.argv[1])
if hashlib.sha256(program.read_bytes()).hexdigest() != "85ca2a0d23dce230094d1356e13922323e36ab227fccd26976c41ea89ad45388":
    raise ValueError("Unexpected baseline")
root = Path("build/m11")
cases = json.loads((root / "cases.json").read_text())["cases"]
with tempfile.TemporaryDirectory() as directory:
    subset = Path(directory) / "subset.json"
    for start in range(0, len(cases), 6):
        subset.write_text(json.dumps({"cases": cases[start:start+6]}))
        result = subprocess.check_output(["uplc-judge", "eval", "--program", program,
                                          "--cases", subset], text=True)
        (root / f"batch-{start}.json").write_text(result)

expected = json.loads((root / "expected.json").read_text())
errors = []
disagreements = []
over_budget = []
limits = json.loads(Path("docs/benchmarks/evidence.json").read_text())["maxTxExecutionUnits"]
for start in range(0, len(cases), 6):
    batch = json.loads((root / f"batch-{start}.json").read_text())
    for item in batch["cases"]:
        name = item["id"]
        want = expected.pop(name)
        if "bool" not in item["result"]:
            errors.append((name, item["result"]))
        elif item["result"]["bool"] != want:
            disagreements.append(name)
        if item["cpu"] > limits["steps"] or item["mem"] > limits["memory"]:
            over_budget.append(name)
print(f"{len(cases)} cases, {len(over_budget)} over the M9 transaction limits")
if errors or disagreements or expected:
    raise SystemExit(f"Errors {errors}, disagreements {disagreements}, missing {list(expected)}")
print("All UPLC decisions match the native verifier")
