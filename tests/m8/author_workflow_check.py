# SPDX-License-Identifier: Apache-2.0
# File: author_workflow_check.py
# Abstract: Exercise unit cases, generation, shrinking, replay and ledger cost
#   reporting across all six Conway purposes through the public compiler command.

import hashlib
import json
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
SUITES = ROOT / "examples/ledger-tests"
CLI = ROOT / "scripts/spc"
PURPOSE_PROJECT = ROOT / "examples/purposes/purposes.gpr"


def command(*args, status=0):
    result = subprocess.run([CLI, *args], capture_output=True, text=True)
    if result.returncode != status:
        raise RuntimeError(f"unexpected exit {result.returncode}: {result.stderr}\n{result.stdout}")
    if status == 2:
        assert not result.stdout and "Traceback" not in result.stderr
        return result.stderr
    return json.loads(result.stdout)


def policy_suite(path, entry, purpose, samples, project=PURPOSE_PROJECT, parameters=("11" * 28,)):
    path.write_text(
        f"PROJECT = {str(project)!r}\nENTRY = {entry!r}\nPURPOSE = {purpose!r}\n"
        f"PARAMETERS = {parameters!r}\n"
        f"EXAMPLES = {samples!r}\n"
        "def transaction(sample):\n"
        "    return {'redeemer': {'int': 0}, 'signers': ['11' * 28], **sample}\n"
    )


def signer_cases(work):
    suite = work / "signers.py"
    issuer = "11" * 28
    for entry, target, project, params, fields in (
        ("Ledger_Matches", "spend", ROOT / "tests/m2/contracts.gpr", (), {"datum": {"int": 0}}),
        ("Issued_Token", "mint", ROOT / "examples/minting/minting.gpr", (issuer, "01"), {"asset_name": "01"}),
        ("Approve_Multiple", "multi", PURPOSE_PROJECT, (issuer,), {"purpose": "vote", "redeemer": {"int": 4}}),
        ("Approve_Multiple", "multi", PURPOSE_PROJECT, (issuer,), {"purpose": "spend", "redeemer": {"int": 1}}),
        ("Approve_Multiple", "multi", PURPOSE_PROJECT, (issuer,), {"purpose": "mint"}),
    ):
        valid = {"expected": "accepted", **fields}
        policy_suite(suite, entry, target, [valid], project, params)
        assert command("test", suite, "--cases", "0")["status"] == "passed"
        for malformed, message in (
            (issuer, "signers must be a sequence"),
            ([issuer, "f" * 55 + "x"], "each required signer must be a 28-byte hexadecimal verification key hash"),
        ):
            policy_suite(suite, entry, target, [{**valid, "signers": malformed}], project, params)
            diagnostic = command("test", suite, "--cases", "0", status=2)
            assert diagnostic.startswith("spc-ledger: " + message), diagnostic


def governance_cases(work):
    suite = work / "governance.py"
    for role, entry, field, good, bad in (
        ("withdraw", "Approve_Withdrawal", "amount", 0, 1),
        ("certify", "Approve_Certificate", "certificate", "deregister", "register"),
        ("vote", "Approve_Vote", "voter", "drep", "committee"),
        ("propose", "Approve_Proposal", "proposal", "parameters", "treasury"),
    ):
        accepted = {"purpose": role, field: good, "expected": "accepted"}
        policy_suite(suite, entry, role, [accepted, {field: bad, "expected": "rejected"},
                                         {field: good, "signers": [], "expected": "rejected"}])
        with suite.open("a") as dst:
            dst.write("BENCHMARKS = {'approved': EXAMPLES[0]}\n")
        result = command("test", suite, "--cases", "0")
        assert result["purpose"] == role and result["status"] == "passed" and result["cases"] == 3
        measured = command("bench", suite)
        row, = measured["benchmarks"]
        assert row["transactionPurpose"] == role and measured["scriptHash"] == result["scriptHash"]
        assert row["steps"] > 0 and row["memory"] > 0
        invalid = -1 if role == "withdraw" else "unsupported"
        policy_suite(suite, entry, role, [{field: invalid, "expected": "rejected"}])
        assert field in command("test", suite, "--cases", "0", status=2)

    policy_suite(suite, "Approve_Vote", "vote", [{"voter": "committee", "expected": "accepted"}])
    with suite.open("a") as dst:
        dst.write("BENCHMARKS = {'committee': EXAMPLES[0]}\n")
    assert "requires an accepted transaction" in command("bench", suite, status=2)

    multi = SUITES / "multi_purpose.py"
    result = command("test", multi, "--cases", "6", "--seed", "17")
    assert result["purpose"] == "multi" and result["status"] == "passed" and result["cases"] >= 18
    measured = command("bench", multi)
    rows = measured["benchmarks"]
    assert len(rows) == 6 and {r["transactionPurpose"] for r in rows} == {
        "spend", "mint", "withdraw", "certify", "vote", "propose"}
    assert measured["scriptHash"] == result["scriptHash"]
    assert all(r["steps"] > 0 and r["memory"] > 0 for r in rows)

    for entry, role, fields in (
        ("Approve_Multiple", "multi", {}),
        ("Approve_Multiple", "multi", {"purpose": "multi"}),
        ("Approve_Multiple", "multi", {"purpose": "unknown"}),
        ("Approve_Vote", "vote", {"purpose": "withdraw"}),
    ):
        policy_suite(suite, entry, role, [{"expected": "accepted", **fields}])
        assert "purpose" in command("test", suite, "--cases", "0", status=2).lower()


def governance_replay(work):
    project = work / "governance.gpr"
    project.write_text(f'with "{ROOT / "library/cardano_contracts.gpr"}";\n'
                       'project Governance is for Source_Dirs use ("."); end Governance;\n')
    source = (PURPOSE_PROJECT.parent / "approve_multiple.adb").read_text()
    ada = work / "approve_multiple.adb"
    ada.write_text(source.replace("Cardano.Contexts.Purpose_Is (Ctx, Action)", "Action >= 0"))
    suite = work / "vote.py"
    policy_suite(suite, "Approve_Multiple", "multi", [], project)
    with suite.open("a") as dst:
        dst.write("def generate(rng):\n"
                  "    return {'purpose': 'vote', 'redeemer': {'int': rng.randint(6, 20)}, 'expected': 'rejected'}\n"
                  "def shrink(sample):\n"
                  "    if sample['redeemer']['int'] > 1:\n"
                  "        yield {**sample, 'purpose': 'withdraw', 'redeemer': {'int': 1}}\n"
                  "        yield {**sample, 'redeemer': {'int': 1}}\n")
    failed = command("test", suite, "--seed", "17", "--cases", "1", status=1)
    assert failed["origin"] == "generated" and failed["transactionPurpose"] == "vote"
    assert failed["original"]["redeemer"]["int"] > 1
    assert failed["sample"]["purpose"] == "vote" and failed["sample"]["redeemer"] == {"int": 1}
    assert (failed["expected"], failed["actual"]) == ("rejected", "accepted")
    casefile = work / "vote-failure.json"
    casefile.write_text(json.dumps(failed))
    replayed = command("test", suite, "--replay", casefile, status=1)
    assert replayed["transactionPurpose"] == "vote" and replayed["sample"] == failed["sample"]
    casefile.write_text(json.dumps({**failed, "transactionPurpose": "withdraw"}))
    assert "transactionPurpose" in command("test", suite, "--replay", casefile, status=2)
    casefile.write_text(json.dumps(failed))
    ada.write_text(source)
    fixed = command("test", suite, "--replay", casefile)
    assert fixed["status"] == "passed" and fixed["scriptHash"] != failed["scriptHash"]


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
        work = Path(temp)
        check(work)
        signer_cases(work)
        governance_cases(work)
        governance_replay(work)
    print("Six-purpose author tests and benchmarks passed, including minimized spending and voting replays.")
