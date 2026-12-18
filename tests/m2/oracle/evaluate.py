#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# File: evaluate.py
# Abstract: Evaluate a serialized V3 spending script with the offline Conway ledger.

"""Evaluate a serialized Plutus V3 script with the offline Conway ledger API."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

TX_INPUT = "01" * 32 + "#0"
# Enterprise test address derived from a synthetic 32-byte zero verification key.
KEY_ADDRESS = "addr_test1vruaegs6djpxaj9vkn8njh9uys63jdaluetqkf5r4w95zhc8sctxa"
PROFILE_SHA = "5f40a34dc4b3f1cf5a156cc63a5a126719dd509cf144e6d5d6d3aa9e3969cdce"
HISTORY_SHA = "737240464c5a780b5c4b6b92775e178f0cca06afd281d38c05f060c97ef0c35a"


def run(*args):
    # Ledger diagnostics print Unicode, including infinity in a validity range.
    return subprocess.run(args, encoding="utf-8", capture_output=True,
                          env={**os.environ, "LC_ALL": "C.UTF-8"})


def checked(*args):
    result = run(*args)
    if result.returncode:
        raise ValueError(result.stderr.strip())
    return result.stdout.strip()


def fixture(directory, name, digest):
    path = directory / name
    if hashlib.sha256(path.read_bytes()).hexdigest() != digest:
        raise ValueError(f"unexpected digest for {path}")
    return path


def save(path, value):
    path.write_text(json.dumps(value), encoding="utf-8")
    return path


def required_signer_args(signers):
    if not isinstance(signers, (list, tuple)):
        raise ValueError("signers must be a sequence of 28-byte verification key hashes")
    args = []
    for signer in signers:
        if not isinstance(signer, str) or len(signer) != 56 or any(c not in "0123456789abcdefABCDEF" for c in signer):
            raise ValueError("each required signer must be a 28-byte hexadecimal verification key hash")
        args.extend(["--required-signer-hash", signer])
    return args


def evaluate(options, work):
    required = required_signer_args(getattr(options, "signers", ()))
    executable = shutil.which("cardano-cli")
    if executable is None:
        raise ValueError("run scripts/m2-setup-oracle and put its tool directory on PATH")
    cli = Path(executable)
    if not checked(cli, "--version").splitlines()[0].startswith("cardano-cli 11.7.0.0 - "):
        raise ValueError("the M2 oracle requires cardano-cli 11.7.0.0")
    protocol_file = fixture(cli.parent, "spc-conway-protocol.json", PROFILE_SHA)
    history_file = fixture(cli.parent, "spc-conway-era-history.json", HISTORY_SHA)
    profile = json.loads(protocol_file.read_bytes())
    limit = profile["maxTxExecutionUnits"]
    for key in ("steps", "memory"):
        value = getattr(options, key)
        if value is not None:
            if not 1 <= value <= limit[key]:
                raise ValueError(f"{key} must be between 1 and {limit[key]}")
            limit[key] = value
    if options.steps is not None or options.memory is not None:
        protocol_file = save(work / "restricted-protocol.json", profile)

    script = options.envelope
    if json.loads(script.read_bytes()).get("type") != "PlutusScriptV3":
        raise ValueError("expected a PlutusScriptV3 text envelope")
    script_hash = checked(cli, "hash", "script", "--script-file", script)
    redeemer = save(work / "redeemer.json", options.redeemer)
    tx_file = work / "unsigned.tx"
    build = [cli, "conway", "transaction", "build-raw", "--tx-in", TX_INPUT]
    # The ledger cost API restricts by the protocol maximum when estimating
    # budgets. The witness fields alone do not change its evaluation limit.
    witness_units = f"({limit['steps']},{limit['memory']})"
    tx_out = f"{KEY_ADDRESS}+1000000"
    tx_input = {"address": KEY_ADDRESS, "value": {"lovelace": 1200000}}
    if options.purpose == "spend":
        tx_input["address"] = checked(cli, "address", "build",
                                      "--payment-script-file", script, "--testnet-magic", "2")
        build += ["--tx-in-script-file", script]
        if options.datum is not None:
            datum = save(work / "datum.json", options.datum)
            tx_input["inlineDatum"] = options.datum
            tx_input["inlineDatumhash"] = checked(cli, "conway", "transaction", "hash-script-data",
                                                  "--script-data-file", datum)
            build.append("--tx-in-inline-datum-present")
        build += ["--tx-in-redeemer-file", redeemer, "--tx-in-execution-units", witness_units]
    else:
        if options.datum is not None:
            raise ValueError("a minting invocation has no spending datum")
        quantity = getattr(options, "quantity", 1)
        token_name = getattr(options, "asset_name", "01")
        if type(quantity) is not int or quantity == 0 or not -(2**63) <= quantity < 2**63:
            raise ValueError("mint quantity must be a nonzero signed 64-bit integer")
        if not isinstance(token_name, str) or len(token_name) > 64 or any(
                c not in "0123456789abcdef" for c in token_name) or len(token_name) % 2:
            raise ValueError("asset name must be 0–32 bytes in lowercase hexadecimal")
        asset = script_hash + (("." + token_name) if token_name else "")
        if quantity > 0:
            tx_out += f"+{quantity} {asset}"
        else:
            tx_input["value"][script_hash] = {token_name: -quantity}
        build += ["--mint", f"{quantity} {asset}", "--mint-script-file", script,
                  "--mint-redeemer-file", redeemer, "--mint-execution-units", witness_units]

    checked(*build, *required, "--tx-out", tx_out, "--fee", "200000",
            "--protocol-params-file", protocol_file, "--out-file", tx_file)
    utxo = save(work / "utxo.json", {TX_INPUT: tx_input})
    result = run(cli, "conway", "transaction", "calculate-plutus-script-cost", "offline",
                 "--start-time-posix", "1666656000", "--era-history-file", history_file,
                 "--protocol-params-file", protocol_file, "--utxo-file", utxo, "--tx-file", tx_file)
    if result.returncode:
        error = result.stderr
        witness = "ScriptWitnessIndexTxIn" if options.purpose == "spend" else "ScriptWitnessIndexMint"
        if (f"Plutus script at: {witness} 0" not in error or script_hash not in error
                or "Script language: PlutusV3" not in error or f"Protocol version: Version {profile['protocolVersion']['major']}" not in error
                or "Script evaluation error: " not in error):
            raise ValueError(error.strip())
        detail = error.split("Script evaluation error: ", 1)[1].split("Script base64", 1)[0].strip()
        reason = "budget" if "due to overspending the budget" in detail else "evaluation"
        return {"result": "rejected", "reason": reason, "detail": detail}

    costs = json.loads(result.stdout)
    if len(costs) != 1 or costs[0]["scriptHash"] != script_hash:
        raise ValueError("expected the ledger to evaluate exactly the supplied script")
    return {"result": "accepted", "scriptHash": script_hash, **costs[0]["executionUnits"]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("envelope", type=Path)
    parser.add_argument("--redeemer", required=True, type=json.loads, help="detailed-schema JSON")
    parser.add_argument("--datum", type=json.loads, help="inline datum in detailed-schema JSON")
    parser.add_argument("--purpose", choices=("spend", "mint"), default="spend")
    parser.add_argument("--steps", type=int, help="override the transaction CPU step limit")
    parser.add_argument("--memory", type=int, help="override the transaction memory limit")
    options = parser.parse_args()
    try:
        with tempfile.TemporaryDirectory(prefix="spc-m2-oracle-") as directory:
            print(json.dumps(evaluate(options, Path(directory))))
    except (OSError, ValueError) as error:
        sys.exit(str(error))


if __name__ == "__main__":
    main()
