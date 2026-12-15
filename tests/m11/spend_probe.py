# SPDX-License-Identifier: Apache-2.0
# File: spend_probe.py
# Abstract: Measure an offline, verification-only Plutus V3 spend with the
#   pinned external baseline. The transaction supplies all three arguments.

import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
from types import SimpleNamespace

sys.path.insert(0, "compiler")
sys.path.insert(0, "tests/m2/oracle")
from plutus_envelope import spending_envelope
from evaluate import evaluate

flat = bytes.fromhex(Path(sys.argv[1]).read_text())
if hashlib.sha256(flat).hexdigest() != "024c04491f0bc74163a6b3d8824b6fced061d2c7ce671fbb2d57606c3a1a6dd4":
    raise ValueError("Unexpected baseline")
source = subprocess.check_output(["uplc", "convert", "--if", "flat", "--of", "textual"],
                                 input=flat).decode()
body = re.fullmatch(r"\(program\s+1\.1\.0\s+(.+)\)\s*", source, re.S).group(1)
# Only the result of the verifier can produce unit. The probe has no escrow policy.
program = f"""(program 1.1.0
  (lam ctx
    [(lam args
      (force [(force (builtin ifThenElse))
        [{body}
          [(force (builtin headList)) args]
          [(force (builtin headList)) [(force (builtin tailList)) args]]
          [(force (builtin headList))
            [(force (builtin tailList)) [(force (builtin tailList)) args]]]]
        (delay (con unit ())) (delay (error))]))
      [(builtin unListData) [(force (builtin headList)) [(force (builtin tailList))
        [(force (force (builtin sndPair))) [(builtin unConstrData) ctx]]]]]]))"""
cases = json.loads(Path("build/m11/cases.json").read_text())["cases"]
args = next(c["args"] for c in cases if c["id"] == "valid.1")
with tempfile.TemporaryDirectory() as directory:
    work = Path(directory)
    script = work / "probe.plutus"
    script.write_text(spending_envelope(program))
    options = SimpleNamespace(envelope=script, datum={"int": 0}, redeemer={"list": args},
                              steps=None, memory=None, purpose="spend")
    result = evaluate(options, work)
    tx = json.loads((work / "unsigned.tx").read_text())
    print("Unsigned transaction bytes", len(bytes.fromhex(tx["cborHex"])))
    print("Script envelope payload bytes", len(bytes.fromhex(json.loads(script.read_text())["cborHex"])))
    print(result)
    if result.get("reason") != "budget":
        raise SystemExit("Expected the pinned spending limit to be exceeded")
    # Only the second, diagnostic evaluation uses enlarged limits.
    # Use the same oracle executable and era history as the restricted run.
    oracle = Path(shutil.which("cardano-cli")).parent
    profile = json.loads((oracle / "spc-conway-protocol.json").read_text())
    profile["maxTxExecutionUnits"] = {"steps": 1_000_000_000_000, "memory": 2_000_000_000}
    diagnostic = work / "diagnostic.json"
    diagnostic.write_text(json.dumps(profile))
    print("Diagnostic enlarged limits", subprocess.check_output([
        "cardano-cli", "conway", "transaction", "calculate-plutus-script-cost", "offline",
        "--start-time-posix", "1666656000", "--era-history-file", oracle / "spc-conway-era-history.json",
        "--protocol-params-file", diagnostic, "--utxo-file", work / "utxo.json",
        "--tx-file", work / "unsigned.tx"], text=True))
