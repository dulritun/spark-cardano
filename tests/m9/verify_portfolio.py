#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# File: verify_portfolio.py
# Abstract: Verify the provenance, identities, decisions and cost claims in
#   the published Conway portfolio against its frozen release manifest.

import argparse
from collections import Counter
import csv
from dataclasses import asdict
import hashlib
import json
from pathlib import Path
import re

from escrow_costs import HISTORY_SHA, PROFILE_SHA, ROOT, workload_shapes

PUBLIC = ROOT / "docs/benchmarks"
REFERENCE = ROOT / "tests/m9/fixtures/aiken-escrow.plutus"
LANGUAGES = ("spark", "aiken")
LIMITS = {"memory": 14_000_000, "steps": 10_000_000_000}
COLUMNS = {
    "outcomes.csv": ("suite", "validator", "case", "expected", "list_length", "iterations",
                     "spark_actual", "spark_steps", "spark_memory", "aiken_actual", "aiken_steps", "aiken_memory"),
    "scripts.csv": ("suite", "validator", "spark_hash", "spark_bytes", "aiken_hash",
                    "aiken_bytes", "aiken_source_sha256"),
    "escrow-costs.csv": ("dimension", "funding_inputs", "change_outputs", "native_assets",
                         "required_signers", "spark_memory", "spark_steps", "aiken_memory", "aiken_steps"),
}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def rows_digest(rows):
    payload = json.dumps(rows, sort_keys=True, separators=(",", ":")).encode()
    return hashlib.sha256(payload).hexdigest()


def table(folder, name, manifest):
    path = folder / name
    require(digest(path) == manifest["publishedTableSha256"][name], f"{name} digest differs")
    with path.open(newline="", encoding="utf-8") as stream:
        reader = csv.DictReader(stream)
        require(tuple(reader.fieldnames) == COLUMNS[name], f"invalid columns in {name}")
        rows = list(reader)
        require(all(None not in row and None not in row.values() for row in rows),
                f"invalid column count in {name}")
        return rows


def check_identity(text, size):
    require(isinstance(text, str) and re.fullmatch(f"[0-9a-f]{{{size}}}", text),
            f"invalid {size}-digit fingerprint")


def check_cost(row, language, resource):
    value = row[language + "_" + resource]
    require(value.isascii() and value.isdecimal() and 0 < int(value) <= LIMITS[resource],
            f"{language} {resource} exceeds the protocol limit or is invalid")
    return int(value)


def load_manifest(folder, reference, receipts):
    manifest = json.loads((folder / "evidence.json").read_bytes())
    require(manifest["schemaVersion"] == 1, "unsupported evidence format")
    check_identity(manifest["testedCompilerCommit"], 40)
    tools = manifest["toolchain"]
    require(tools["aiken"] == "aiken v1.1.24+bacbeb3" and tools["gnatmake"] == "GNATMAKE 16.1.0"
            and tools["cardano-cli"].startswith("cardano-cli 11.7.0.0 - ")
            and tools["uplc"].startswith("1.73.0.0 - git rev 889179340895f53f3fbf00502d220fedfbb5b737 "),
            "unexpected measurement toolchain")
    require(manifest["protocolVersion"] == {"major": 10, "minor": 0}
            and manifest["maxTxExecutionUnits"] == LIMITS
            and manifest["protocolParametersSha256"] == PROFILE_SHA
            and manifest["eraHistorySha256"] == HISTORY_SHA, "unexpected ledger profile")
    require(set(manifest["publishedTableSha256"]) == COLUMNS.keys(), "unexpected table set")
    require(digest(reference) == manifest["aikenEscrowEnvelopeSha256"], "Aiken envelope digest differs")

    frozen = {}
    for suite, spec in manifest["suites"].items():
        require(re.fullmatch("[a-z][a-z-]*", suite), "invalid suite label")
        for validator, identities in spec["scripts"].items():
            frozen[suite, validator] = identities
        check_identity(spec["rawReceiptSha256"], 64)
        if receipts is not None:
            require(digest(receipts / (suite + ".json")) == spec["rawReceiptSha256"],
                    f"raw receipt differs for {suite}")
    check_identity(manifest["scalingReceiptSha256"], 64)
    if receipts is not None:
        require(digest(receipts / "scaling.json") == manifest["scalingReceiptSha256"],
                "raw scaling receipt differs")

    return manifest, frozen


def check_scripts(folder, manifest, frozen):
    scripts = {}
    smaller = 0
    for row in table(folder, "scripts.csv", manifest):
        pair = row["suite"], row["validator"]
        require(pair in frozen and pair not in scripts, f"unexpected or duplicate artifact {pair}")
        for key, width in (("spark_hash", 56), ("aiken_hash", 56), ("aiken_source_sha256", 64)):
            check_identity(row[key], width)
            require(row[key] == frozen[pair][key], f"{pair} {key} differs from manifest")
        for lang in LANGUAGES:
            size = row[lang + "_bytes"]
            require(size.isascii() and size.isdecimal() and int(size) > 0
                    and size == frozen[pair][lang + "_bytes"], f"{lang} size differs for {pair}")
        smaller += int(row["aiken_bytes"]) < int(row["spark_bytes"])
        scripts[pair] = row
    require(scripts.keys() == frozen.keys(), "missing artifact")

    return scripts, smaller


def check_outcomes(folder, manifest, scripts):
    outcomes = {}
    counts = Counter()
    cheaper = 0
    exercised = set()
    for row in table(folder, "outcomes.csv", manifest):
        pair = row["suite"], row["validator"]
        key = (*pair, row["case"])
        expected = row["expected"]
        for field in ("list_length", "iterations"):
            value = row[field]
            require(value == "" or (value.isascii() and value.isdecimal()), f"invalid {field} for {key}")
        require(pair in scripts and row["case"] and key not in outcomes,
                f"unknown artifact or duplicate outcome {key}")
        require(expected in ("accepted", "rejected"), f"unexpected decision for {key}")
        counts[row["suite"], expected] += 1
        outcomes[key] = row
        exercised.add(pair)
        for lang in LANGUAGES:
            require(row[lang + "_actual"] == expected, f"incorrect {lang} decision for {key}")
            for resource in LIMITS:
                if expected == "accepted":
                    check_cost(row, lang, resource)
                else:
                    require(row[lang + "_" + resource] == "", f"rejection reported costs for {key}")
        if expected == "accepted":
            cheaper += all(int(row["aiken_" + k]) < int(row["spark_" + k]) for k in LIMITS)
    require(exercised == scripts.keys(), "artifact without cases")
    for suite, spec in manifest["suites"].items():
        for decision in ("accepted", "rejected"):
            require(counts[suite, decision] == spec[decision], f"{suite} {decision} count differs")
        actual_rows = [row for row in outcomes.values() if row["suite"] == suite]
        require(rows_digest(actual_rows) == spec["outcomeRowsSha256"], f"{suite} raw outcome projection differs")
    accepted = sum(counts[s, "accepted"] for s in manifest["suites"])
    rejected = len(outcomes) - accepted

    return outcomes, accepted, rejected, cheaper


def check_sweep(folder, manifest):
    sweep = table(folder, "escrow-costs.csv", manifest)
    shapes = list(workload_shapes())
    require(len(sweep) == len(shapes), "scaling case count differs")
    for row, (dimension, shape) in zip(sweep, shapes):
        require(row["dimension"] == dimension and all(int(row[k]) == v for k, v in asdict(shape).items()),
                "scaling shape differs")
        for lang in LANGUAGES:
            for resource in LIMITS:
                check_cost(row, lang, resource)

    return sweep


def check_claims(readme, manifest, scripts, outcomes, accepted, rejected, cheaper, smaller, sweep):
    require((len(outcomes), len(scripts), accepted, rejected, len(sweep)) == (295, 19, 92, 203, 18),
            "frozen portfolio counts differ")
    require(smaller == len(scripts) and cheaper == accepted, "comparative efficiency claim differs")
    summary = (f"Both implementations matched all {len(outcomes)} expected decisions across {len(scripts)} "
               f"validator pairs. Each accepted {accepted} cases and rejected {rejected}. The {len(sweep)} "
               "escrow scaling transactions were run separately, and each was accepted by both scripts. "
               f"Aiken emitted the smaller envelope in all {smaller} pairs and used fewer steps and memory "
               f"units for all {cheaper} accepted portfolio cases under this cost model.")
    require(summary in readme and f"commit `{manifest['testedCompilerCommit']}`" in readme,
            "published portfolio summary or revision differs")
    checks = (("One funding input, one change output, no tokens, one signer", sweep[0]),
              ("Sixteen funding inputs, other dimensions at baseline", next(row for row in sweep
               if row["dimension"] == "funding_inputs" and row["funding_inputs"] == "16")),
              ("Sixteen funding inputs, change outputs, asset policies and signers each", sweep[-1]))
    for label, row in checks:
        values = [f"{int(row[lang+'_'+k]):,}" for k in ("steps", "memory") for lang in LANGUAGES]
        require("| " + " | ".join([label, *values]) + " |" in readme, "published escrow table differs")
    score = outcomes["language-reuse", "score", "interval length 64"]
    size = scripts["language-reuse", "score"]
    text = (f"the {size['spark_bytes']}-byte SPARK script uses {int(score['spark_steps']):,} steps and "
            f"{int(score['spark_memory']):,} memory units. The {size['aiken_bytes']}-byte Aiken script uses "
            f"{int(score['aiken_steps']):,} steps and {int(score['aiken_memory']):,} memory units.")
    require(text in readme and outcomes["language-reuse", "score", "interval length 65"]["expected"] == "rejected",
            "published range comparison differs")
    state = scripts["language-reuse", "transition"]
    require(f"{state['spark_bytes']} bytes in SPARK and {state['aiken_bytes']} bytes in Aiken." in readme,
            "published transition sizes differ")
    escrow = scripts["native-escrow", "native-escrow"]
    require(f"The SPARK escrow contains {int(escrow['spark_bytes']):,} bytes and the Aiken escrow contains "
            f"{int(escrow['aiken_bytes']):,}." in readme, "published escrow sizes differ")
    baseline, inputs = checks[0][1], checks[1][1]
    steps = int(inputs["spark_steps"]) - int(baseline["spark_steps"])
    memory = int(inputs["spark_memory"]) - int(baseline["spark_memory"])
    single_axis = [row for row in sweep if row["dimension"] not in ("combined", "baseline", "funding_inputs")]
    require(all(int(row["spark_steps"]) < int(inputs["spark_steps"]) and
                int(row["spark_memory"]) < int(inputs["spark_memory"]) for row in single_axis),
            "funding inputs are no longer the most expensive individual sweep")
    require(f"{steps:,} SPARK steps and {memory:,} memory units." in readme, "published input growth differs")


def verify(folder=PUBLIC, reference=REFERENCE, receipts=None):
    manifest, frozen = load_manifest(folder, reference, receipts)
    scripts, smaller = check_scripts(folder, manifest, frozen)
    outcomes, accepted, rejected, cheaper = check_outcomes(folder, manifest, scripts)
    sweep = check_sweep(folder, manifest)
    check_claims((folder / "README.md").read_text(), manifest, scripts, outcomes,
                 accepted, rejected, cheaper, smaller, sweep)
    require(rows_digest(sweep) == manifest["scalingRowsSha256"], "raw scaling projection differs")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--receipts", type=Path, help="also verify the original private JSON receipts")
    verify(receipts=parser.parse_args().receipts)
    print("Verified the frozen M9 portfolio, identities and publication claims.")
