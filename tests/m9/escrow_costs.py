#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# File: escrow_costs.py
# Abstract: Measure two serialized escrow validators against matched Conway
#   spending transactions as inputs, outputs, native assets and signers grow.

import argparse
import csv
from dataclasses import asdict, dataclass, replace
import json
from pathlib import Path
import shutil
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tests/m5"))
from escrow_ledger import (
    COLLATERAL_REF, DEADLINE_MS, DEADLINE_SLOT, FEE, HISTORY_SHA, KEY_ADDRESS,
    LOCKED_LOVELACE, PROFILE_SHA, START_SECONDS, checked, fixture, public_identities, save,
)


@dataclass(frozen=True)
class Shape:
    funding_inputs: int = 1
    change_outputs: int = 1
    native_assets: int = 0
    required_signers: int = 1


def workload_shapes():
    base = Shape()
    yield "baseline", base
    for field in asdict(base):
        counts = (1, 4, 8, 16) if field == "native_assets" else (2, 4, 8, 16)
        for count in counts:
            yield field, replace(base, **{field: count})
    yield "combined", Shape(16, 16, 16, 16)


def measure(cli, script, script_address, script_hash, profile, history, limit,
            addresses, hashes, shape, work):
    datum = {"constructor": 0, "fields": [
        {"bytes": hashes["buyer"]}, {"bytes": hashes["seller"]}, {"int": DEADLINE_MS}]}
    datum_path = save(work / "datum.json", datum)
    # Each independent policy contributes a single distinct native asset.
    assets = {i.to_bytes(28, "big").hex(): {"01": 1}
              for i in range(1, shape.native_assets + 1)}
    own_ref = "ff" * 32 + "#0"  # Last regular input in the ledger's canonical order.
    utxos = {own_ref: {
        "address": script_address, "inlineDatum": datum,
        "inlineDatumhash": checked(cli, "conway", "transaction", "hash-script-data",
                                   "--script-data-file", datum_path),
        "value": {"lovelace": LOCKED_LOVELACE, **assets}},
        COLLATERAL_REF: {"address": KEY_ADDRESS, "value": {"lovelace": 5_000_000}}}
    build = [cli, "conway", "transaction", "build-raw", "--tx-in-collateral", COLLATERAL_REF]
    # Give each funding input enough ada to cover all change outputs at every scale.
    coins = 40_000_000
    for i in range(shape.funding_inputs):
        ref = i.to_bytes(32, "big").hex() + "#0"
        utxos[ref] = {"address": KEY_ADDRESS, "value": {"lovelace": coins}}
        build += ["--tx-in", ref]
    build += ["--tx-in", own_ref, "--tx-in-script-file", script, "--tx-in-inline-datum-present",
              "--tx-in-redeemer-file", save(work / "redeemer.json", {"int": 0}),
              "--tx-in-execution-units", f"({limit['steps']},{limit['memory']})",
              "--invalid-hereafter", str(DEADLINE_SLOT)]
    signers = [i.to_bytes(28, "big").hex() for i in range(1, shape.required_signers)]
    if signers and max(signers) >= hashes["buyer"]:
        raise ValueError("synthetic signer would not precede the buyer")
    for signer in [*signers, hashes["buyer"]]:
        build += ["--required-signer-hash", signer]
    change, remainder = divmod(coins * shape.funding_inputs - FEE, shape.change_outputs)
    for i in range(shape.change_outputs):
        build += ["--tx-out", f"{KEY_ADDRESS}+{change + (remainder if i == 0 else 0)}"]
    payout = f"{addresses['seller']}+{LOCKED_LOVELACE}"
    for policy in assets:
        payout += f"+1 {policy}.01"
    tx = work / "unsigned.tx"
    checked(*build, "--tx-out", payout, "--fee", str(FEE),
            "--protocol-params-file", profile, "--out-file", tx)
    results = json.loads(checked(
        cli, "conway", "transaction", "calculate-plutus-script-cost", "offline",
        "--start-time-posix", str(START_SECONDS), "--era-history-file", history,
        "--protocol-params-file", profile, "--utxo-file", save(work / "utxo.json", utxos),
        "--tx-file", tx))
    if len(results) != 1 or results[0]["scriptHash"] != script_hash:
        raise ValueError("unexpected escrow spending witness")
    units = results[0]["executionUnits"]
    for resource in ("steps", "memory"):
        if not 0 < units[resource] <= limit[resource]:
            raise ValueError(f"escrow exceeds {resource} budget for {shape}")
    return units


def compare(spark, aiken, work):
    executable = shutil.which("cardano-cli")
    if executable is None:
        raise ValueError("add cardano-cli and its pinned fixtures to PATH")
    cli = Path(executable)
    if not checked(cli, "--version").startswith("cardano-cli 11.7.0.0 - "):
        raise ValueError("expected cardano-cli 11.7.0.0")
    profile = fixture(cli.parent, "spc-conway-protocol.json", PROFILE_SHA)
    history = fixture(cli.parent, "spc-conway-era-history.json", HISTORY_SHA)
    limits = json.loads(profile.read_bytes())["maxTxExecutionUnits"]
    addresses, hashes = public_identities(cli, work)
    artifacts = {}
    measurements = [{"dimension": axis, "shape": asdict(shape)} for axis, shape in workload_shapes()]
    scripts = {"spark": spark, "aiken": aiken}
    for language, script in scripts.items():
        envelope = json.loads(script.read_bytes())
        if envelope["type"] != "PlutusScriptV3":
            raise ValueError(f"{language} expected a PlutusScriptV3 envelope")
        script_hash = checked(cli, "hash", "script", "--script-file", script)
        script_address = checked(cli, "address", "build", "--payment-script-file", script,
                                 "--testnet-magic", "2")
        artifacts[language] = {"scriptHash": script_hash, "envelopeCborHexBytes":
                               len(bytes.fromhex(envelope["cborHex"]))}
        for row in measurements:
            row[language] = measure(cli, script, script_address, script_hash, profile, history,
                                    limits, addresses, hashes, Shape(**row["shape"]), work)
    return {"profileSha256": PROFILE_SHA, "eraHistorySha256": HISTORY_SHA,
            "maxTxExecutionUnits": limits, "artifacts": artifacts, "measurements": measurements}


def check_baseline(report, *, input_scan=False):
    tables = ROOT / "docs/benchmarks"
    if input_scan and report != json.loads((tables / "escrow-input-scan.json").read_bytes()):
        raise ValueError("measured escrow sweep differs from the published input-scan result")
    with (tables / "scripts.csv").open(newline="") as stream:
        escrow = next(row for row in csv.DictReader(stream) if row["suite"] == "native-escrow")
    if set(report["artifacts"]) != {"spark", "aiken"}:
        raise ValueError("baseline requires SPARK and Aiken escrows")
    for lang, artifact in report["artifacts"].items():
        if input_scan and lang == "spark":
            continue  # The candidate hash and size are bound by its own report.
        if (escrow[lang + "_hash"] != artifact["scriptHash"] or
                int(escrow[lang + "_bytes"]) != artifact["envelopeCborHexBytes"]):
            raise ValueError(f"{lang} escrow differs from the frozen artifact")
    with (tables / "escrow-costs.csv").open(newline="") as stream:
        baseline = list(csv.DictReader(stream))
    if len(baseline) != len(report["measurements"]):
        raise ValueError("escrow scaling case count differs")
    for saved, measured in zip(baseline, report["measurements"]):
        if (saved["dimension"] != measured["dimension"] or
                any(int(saved[key]) != val for key, val in measured["shape"].items())):
            raise ValueError("escrow scaling fixture differs")
        for lang in report["artifacts"]:
            for key, actual in measured[lang].items():
                original = int(saved[lang + "_" + key])
                if input_scan and lang == "spark":
                    if actual >= original:
                        raise ValueError(f"SPARK {key} did not improve for {measured['shape']}")
                elif original != actual:
                    raise ValueError(f"{lang} {key} differs for {measured['shape']}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("spark", type=Path, help="SPARK for Cardano escrow envelope")
    parser.add_argument("aiken", nargs="?", type=Path, default=ROOT / "tests/m9/fixtures/aiken-escrow.plutus",
                        help="Aiken escrow envelope (default: the frozen public reference)")
    checks = parser.add_mutually_exclusive_group()
    checks.add_argument("--check-baseline", action="store_true", help="reproduce the historical M9 measurements")
    checks.add_argument("--check-input-scan", action="store_true",
                        help="reproduce the optimized sweep and check its savings against M9")
    options = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="spc-escrow-costs-") as scratch:
        report = compare(options.spark, options.aiken, Path(scratch))
        if options.check_baseline or options.check_input_scan:
            check_baseline(report, input_scan=options.check_input_scan)
        print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
