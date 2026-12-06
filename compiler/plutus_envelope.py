# SPDX-License-Identifier: Apache-2.0
# File: plutus_envelope.py
# Abstract: Encode a Plutus V3 script in a Cardano text envelope.

"""Serialize the Ada compiler's V3 program with the pinned Plutus CLI."""

import json
import subprocess

PLUTUS_VERSION = "1.73.0.0"
PLUTUS_REVISION = "889179340895f53f3fbf00502d220fedfbb5b737"


def pinned_uplc_version():
    result = subprocess.run(["uplc", "--version"], capture_output=True, text=True)
    version = result.stdout.strip()
    if result.returncode or version.split(" - ")[:2] != [PLUTUS_VERSION, "git rev " + PLUTUS_REVISION]:
        raise ValueError(f"requires uplc {PLUTUS_VERSION} at {PLUTUS_REVISION}, found {version}")
    return version


def serialized_code(program):
    pinned_uplc_version()
    # The upstream hex format is ledger-serialized UPLC (CBOR-wrapped Flat).
    result = subprocess.run(
        ["uplc", "convert", "--input-format", "textual", "--output-format", "hex"],
        input=program, capture_output=True, text=True,
    )
    if result.returncode:
        raise ValueError("Plutus V3 serialization failed\n" + result.stderr.rstrip())
    return result.stdout.strip()


def script_envelope(program, target):
    return json.dumps({
        "type": "PlutusScriptV3",
        "description": {"plutus-v3-spending": "spark-cardano spending validator",
                        "plutus-v3-minting": "spark-cardano minting policy"}.get(
                            target, "spark-cardano " + target.removeprefix("plutus-v3-") + " validator"),
        "cborHex": serialized_code(program),
    }, indent=2) + "\n"


def spending_envelope(program):
    return script_envelope(program, "plutus-v3-spending")
