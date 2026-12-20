#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# File: run.py
# Abstract: Rebuild four public policy pairs and compare three compilers under one ledger profile.

"""Rebuild and evaluate baseline SPARK, protocol-11 SPARK, and public Aiken policies."""

import argparse
from decimal import Decimal, ROUND_CEILING
import hashlib
import importlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
from types import SimpleNamespace

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
BASELINE = "5c3977f6ae89c7ee3030c9f53afd12ced56df514"
AIKEN_VERSION = "aiken v1.1.24+bacbeb3"
EVIDENCE_SOURCES = (
    "examples/escrow/escrow.adb", "examples/escrow/escrow_types.ads", "examples/escrow/escrow.gpr",
    "examples/minting/issued_token.adb", "examples/minting/minting.gpr",
    "examples/counter/advance_counter.adb", "examples/counter/counter.gpr",
    "tests/m6/boolean_case_validator.adb", "tests/m2/oracle/evaluate.py",
    "tests/m5/escrow_ledger.py", "tests/m6/mint_ledger.py", "tests/m6/counter_ledger.py",
)


def run(*args, cwd=None):
    result = subprocess.run(args, cwd=cwd, text=True, capture_output=True,
                            env={**os.environ, "PYTHONDONTWRITEBYTECODE": "1"})
    if result.returncode:
        raise ValueError(f"{args[0]}: {(result.stderr or result.stdout).strip()}")
    return result.stdout.strip()


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def envelope(path):
    document = json.loads(path.read_bytes())
    if document.get("type") != "PlutusScriptV3":
        raise ValueError(f"{path}: expected PlutusScriptV3")
    return {"bytes": len(bytes.fromhex(document["cborHex"])), "sha256": sha(path),
            "script_hash": run("cardano-cli", "hash", "script", "--script-file", path)}


def build_spark(root, output, optimized):
    extra = ["--protocol-major", "11"] if optimized else []
    commands = {
        "branches": [root / "scripts/spark-cardano", ROOT / "tests/m6/boolean_case_validator.adb",
                     "--target", "plutus-v3-spending", *extra],
        "escrow": [root / "scripts/spc", "build", root / "examples/escrow/escrow.gpr",
                   "--entry", "Escrow", "--target", "plutus-v3-spending", *extra],
        "mint": [root / "scripts/spc", "build", root / "examples/minting/minting.gpr",
                 "--entry", "Issued_Token", "--target", "plutus-v3-minting", *extra,
                 "--param-bytes", "11" * 28, "--param-bytes", "535043"],
        "counter": [root / "scripts/spc", "build", root / "examples/counter/counter.gpr",
                    "--entry", "Advance_Counter", "--target", "plutus-v3-spending", *extra],
    }
    paths = {}
    for name, command in commands.items():
        path = output / f"{name}.plutus"
        run(*command, "-o", path)
        paths[name] = path
    return paths


def build_aiken(output):
    source = output / "aiken-project"
    shutil.copytree(HERE / "aiken", source, ignore=shutil.ignore_patterns("build", "plutus.json"))
    if run("aiken", "--version") != AIKEN_VERSION:
        raise ValueError("use the pinned Aiken 1.1.24 build")
    run("aiken", "build", cwd=source)
    paths = {}
    for name, module in (("branches", "branches"), ("escrow", "escrow_public"),
                         ("mint", "issued_public"), ("counter", "counter_public")):
        path = output / f"{name}.plutus"
        path.write_text(run("aiken", "blueprint", "convert", "-m", module, "-v", module,
                            cwd=source) + "\n", encoding="utf-8")
        paths[name] = path
    return paths


def ledger_profile(work):
    sys.path[:0] = [str(ROOT / "tests/m2/oracle"), str(ROOT / "tests/m5"),
                    str(ROOT / "tests/m6")]
    oracle = importlib.import_module("evaluate")
    escrow = importlib.import_module("escrow_ledger")
    mint = importlib.import_module("mint_ledger")
    counter = importlib.import_module("counter_ledger")
    cli = Path(shutil.which("cardano-cli") or "")
    if not cli.is_file() or not run(cli, "--version").startswith("cardano-cli 11.7.0.0 - "):
        raise ValueError("use cardano-cli 11.7.0.0 from scripts/m2-setup-oracle")
    original_fixture = oracle.fixture
    protocol10 = original_fixture(cli.parent, "spc-conway-protocol.json", oracle.PROFILE_SHA)
    history = original_fixture(cli.parent, "spc-conway-era-history.json", oracle.HISTORY_SHA)
    params = json.loads(protocol10.read_bytes())
    if params["protocolVersion"] != {"major": 10, "minor": 0}:
        raise ValueError("expected pinned protocol 10 input")
    params["protocolVersion"]["major"] = 11
    protocol11 = work / "conway-11.json"
    protocol11.write_text(json.dumps(params), encoding="utf-8")
    digest = sha(protocol11)

    def fixture(directory, name, expected):
        if name == "spc-conway-protocol.json" and expected == digest:
            return protocol11
        return original_fixture(directory, name, expected)

    for module in (oracle, escrow, mint, counter):
        module.fixture = fixture
        module.PROFILE_SHA = digest
    return oracle, escrow, mint, counter, params, {
        "protocol_10_sha256": sha(protocol10), "protocol_11_sha256": digest,
        "era_history_sha256": sha(history), "protocol_version": "11.0",
    }


def units(actual):
    if actual["result"] == "rejected":
        if actual.get("reason") != "evaluation" or not actual.get("detail"):
            raise ValueError("rejected case lacks an evaluator failure trace")
        return {"result": "rejected"}
    values = actual.get("executionUnits", actual)
    if isinstance(values, list):
        values = {key: sum(item[key] for item in values) for key in ("steps", "memory")}
    return {"result": "accepted", "steps": values["steps"], "memory": values["memory"]}


def fee(row, params):
    if row["result"] != "accepted":
        return row
    prices = params["executionUnitPrices"]
    amount = (Decimal(row["steps"]) * Decimal(str(prices["priceSteps"]))
              + Decimal(row["memory"]) * Decimal(str(prices["priceMemory"])))
    row["execution_fee_lovelace"] = int(amount.to_integral_value(rounding=ROUND_CEILING))
    return row


def selected_cases(escrow, mint, counter):
    wanted = {
        "escrow": {"10 ADA release", "10 ADA refund", "refund starting exactly at deadline (inclusive)",
                   "release without a required signer", "release redirected to buyer", "partial ADA payout"},
        "mint": {"issuer mints one token", "issuer burns one token", "mint without required signer",
                 "requested mint of two", "wrong token name", "unsupported action"},
        "counter": {"first increment", "third increment", "terminal close", "skip a state",
                    "wrong output state", "no continuation", "extra continuation"},
    }
    for name, module in (("escrow", escrow), ("mint", mint), ("counter", counter)):
        original = module.cases if name == "escrow" else module.fixtures
        filtered = [item for item in original() if item[0] in wanted[name]]
        if {item[0] for item in filtered} != wanted[name]:
            raise ValueError(f"missing {name} fixture")
        if name == "escrow":
            module.cases = lambda rows=filtered: rows
        else:
            module.fixtures = lambda rows=filtered: rows


def measure(paths, work, modules, params):
    oracle, escrow, mint, counter = modules
    selected_cases(escrow, mint, counter)
    expected_branches = [
        (0, 0, True), (1, 0, False), (2**31 - 1, 0, False),
        (2**31 - 1, 1, True), (-2, 2, True), (-1, 2, False),
        (1, 2, True), (2**31 - 1, 2, False), (0, 3, False),
    ]
    results = {}
    for policy in ("branches", "escrow", "mint", "counter"):
        rows = {}
        failures = {}
        for language in ("baseline", "optimized", "aiken"):
            envelope_path = paths[language][policy]
            scratch = work / policy / language
            scratch.mkdir(parents=True)
            if policy == "branches":
                cases = []
                for datum, action, expected in expected_branches:
                    opts = SimpleNamespace(envelope=envelope_path, purpose="spend",
                                           datum={"int": datum}, redeemer={"int": action},
                                           steps=None, memory=None)
                    actual = oracle.evaluate(opts, scratch)
                    if datum == 2**31 - 1 and action == 2 and language != "aiken":
                        if "spark-cardano:integer-overflow" not in actual.get("detail", ""):
                            raise ValueError("checked Ada overflow failure was not preserved")
                    cases.append((f"datum={datum}, action={action}", expected, actual))
            else:
                source = {"escrow": escrow, "mint": mint, "counter": counter}[policy]
                cases = [(row["case"], row["expected"] == "accepted", row["actual"])
                         for row in source.ledger_cases(envelope_path, scratch)]
            for label, expected, actual in cases:
                row = fee(units(actual), params)
                if (row["result"] == "accepted") != expected:
                    raise ValueError(f"{policy} {language} {label}: {row}, expected {expected}")
                rows.setdefault(label, {"expected": "accepted" if expected else "rejected"})[language] = row
                if not expected and language != "aiken":
                    failures.setdefault(label, {})[language] = actual["detail"]
        for label, traces in failures.items():
            if traces.get("baseline") != traces.get("optimized"):
                raise ValueError(f"{policy} {label}: SPARK failure trace changed")
            rows[label]["spark_failure_trace_equal"] = True
        results[policy] = {"scripts": {name: envelope(paths[name][policy]) for name in paths},
                           "cases": [{"name": name, **row} for name, row in rows.items()]}
    return results


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--baseline-ref", default=BASELINE)
    parser.add_argument("--save", action="store_true", help="write results.json beside this runner")
    options = parser.parse_args()
    baseline_sha = run("git", "rev-parse", options.baseline_ref + "^{commit}", cwd=ROOT)
    if options.baseline_ref == BASELINE and baseline_sha != BASELINE:
        raise ValueError("baseline revision mismatch")
    if run("gnatmake", "--version").splitlines()[0] != "GNATMAKE 16.1.0":
        raise ValueError("use pinned GNAT 16.1.0")
    with tempfile.TemporaryDirectory(prefix="spc-public-bench-") as directory:
        work = Path(directory)
        baseline = work / "baseline"
        baseline.mkdir()
        archive = work / "baseline.tar"
        run("git", "archive", "-o", archive, baseline_sha, cwd=ROOT)
        run("tar", "-xf", archive, cwd=baseline)
        paths = {}
        for name, source, opt in (("baseline", baseline, False), ("optimized", ROOT, True)):
            target = work / name
            target.mkdir(exist_ok=True)
            paths[name] = build_spark(source, target, opt)
        compatibility = {}
        default = work / "protocol10"
        default.mkdir()
        for name, path in build_spark(ROOT, default, False).items():
            compatibility[name] = path.read_bytes() == paths["baseline"][name].read_bytes()
        if not all(compatibility.values()):
            raise ValueError(f"protocol 10 artifact changed: {compatibility}")
        target = work / "aiken"
        target.mkdir()
        paths["aiken"] = build_aiken(target)
        oracle, escrow, mint, counter, params, ledger = ledger_profile(work)
        results = measure(paths, work / "ledger", (oracle, escrow, mint, counter), params)
        report = {
            "versions": {"baseline_commit": baseline_sha,
                         "optimized_compiler_commit": run("git", "log", "-1", "--format=%H", "--",
                                                           "compiler/ada", "scripts/spark-cardano", cwd=ROOT),
                         "runner_sha256": sha(HERE / "run.py"),
                         "optimized_source_dirty": bool(run("git", "status", "--porcelain", "--",
                                                             "compiler", "library", "scripts/spark-cardano",
                                                             "docs/benchmarks/boolean-case/aiken",
                                                             *EVIDENCE_SOURCES, cwd=ROOT)),
                         "aiken": run("aiken", "--version"),
                         "cardano_cli": run("cardano-cli", "--version").splitlines()[0],
                         "gnatmake": run("gnatmake", "--version").splitlines()[0],
                         "uplc": run("uplc", "--version")},
            "ledger": ledger, "protocol_10_byte_identical": compatibility,
            "aiken_source_sha256": {
                str(path.relative_to(HERE)): sha(path)
                for path in (HERE / "aiken/aiken.toml", HERE / "aiken/aiken.lock",
                             *sorted((HERE / "aiken/validators").glob("*.ak")))
            },
            "evidence_source_sha256": {name: sha(ROOT / name) for name in EVIDENCE_SOURCES},
            "policies": results,
        }
        output = json.dumps(report, indent=2) + "\n"
    if options.save:
        (HERE / "results.json").write_text(output, encoding="utf-8")
    else:
        print(output, end="")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError) as error:
        sys.exit(str(error))
