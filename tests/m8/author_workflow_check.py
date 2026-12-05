# SPDX-License-Identifier: Apache-2.0
# File: author_workflow_check.py
# Abstract: Exercise unit cases, generation, shrinking, replay and ledger cost
#   reporting through the compiler command with a deliberately weakened validator.

import hashlib
import json
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
SUITES = ROOT / "examples/ledger-tests"
CLI = ROOT / "scripts/spc"


def command(*args, status=0):
    result = subprocess.run([CLI, *args], capture_output=True, text=True)
    if result.returncode != status:
        raise RuntimeError(f"unexpected exit {result.returncode}: {result.stderr}\n{result.stdout}")
    if status == 2:
        assert not result.stdout and "Traceback" not in result.stderr
        return result.stderr
    return json.loads(result.stdout)


def check(work):
    for suite in ("mint_policy.py", "ledger_matches.py"):
        cases = command("test", SUITES / suite, "--seed", "17", "--cases", "3")
        assert cases["status"] == "passed" and cases["cases"] >= 6
        bench = command("bench", SUITES / suite)
        assert bench["scriptHash"] == cases["scriptHash"] and bench["serializedBytes"] > 0
        assert all(x["steps"] > 0 and x["memory"] > 0 for x in bench["benchmarks"])
        if suite == "mint_policy.py":
            assert bench["benchmarks"][-1]["steps"] > bench["benchmarks"][0]["steps"]

    source = (ROOT / "tests/m2/fixtures/ledger_matches.adb").read_text()
    (work / "contracts.gpr").write_text('project Contracts is for Source_Dirs use ("."); end Contracts;\n')
    ada = work / "ledger_matches.adb"
    ada.write_text(source.replace("return Datum = Redeemer;", "return Datum <= Redeemer;"))
    suite = work / "equality.py"
    fixture = (SUITES / "ledger_matches.py").read_text().replace("../../tests/m2/contracts.gpr", "contracts.gpr")
    # Generate a mismatch away from the minimum, then use the real author's
    # shrinker and predicate. Revisiting the case must fail on the weakened code.
    suite.write_text(fixture + "\nEXAMPLES = []\ndef generate(rng):\n    return [rng.randint(4, 30), 100]\n")
    mismatch = command("test", suite, "--seed", "817", "--cases", "1", status=1)
    assert mismatch["suiteSha256"] == hashlib.sha256(suite.read_bytes()).hexdigest()
    assert mismatch["sample"] == [0, 1] and mismatch["original"] != mismatch["sample"]
    assert (mismatch["expected"], mismatch["actual"]) == ("rejected", "accepted")
    casefile = work / "failure.json"
    casefile.write_text(json.dumps(mismatch))
    reproduced = command("test", suite, "--replay", casefile, status=1)
    assert reproduced["origin"] == "replay" and reproduced["sample"] == mismatch["sample"]
    suite_source = suite.read_bytes()
    suite.write_bytes(suite_source + b"\n# revised suite\n")
    assert "replay mismatch for suiteSha256" in command("test", suite, "--replay", casefile, status=2)
    suite.write_bytes(suite_source)
    for field in ("protocolParametersSha256", "eraHistorySha256"):
        casefile.write_text(json.dumps({**mismatch, field: "0" * 64}))
        assert f"replay mismatch for {field}" in command("test", suite, "--replay", casefile, status=2)
    for field in ("suiteSha256", "protocolParametersSha256", "eraHistorySha256", "sample"):
        casefile.write_text(json.dumps({k: v for k, v in mismatch.items() if k != field}))
        assert f"missing required field {field}" in command("test", suite, "--replay", casefile, status=2)
    casefile.write_text(json.dumps(mismatch))
    ada.write_text(source)
    fixed = command("test", suite, "--replay", casefile)
    assert fixed["status"] == "passed" and fixed["scriptHash"] != mismatch["scriptHash"]


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="spc-author-workflow-") as temp:
        check(Path(temp))
    print("Spending and minting unit/property/benchmark cases passed, including minimized replay and fix.")
