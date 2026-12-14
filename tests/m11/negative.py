# SPDX-License-Identifier: Apache-2.0
# File: negative.py
# Abstract: Require GNATprove to catch a broken coefficient reduction in an isolated copy.

from pathlib import Path
import shutil
import subprocess
import tempfile

with tempfile.TemporaryDirectory() as directory:
    root = Path(directory)
    shutil.copytree("library", root / "library")
    source = root / "library/cardano-ml_dsa_44.adb"
    original = source.read_text()
    expression = "return Coefficient is (Value mod Q)"
    if original.count(expression) != 1:
        raise ValueError("Reduction expression changed")
    line = original[:original.index(expression)].count("\n") + 1
    source.write_text(original.replace(expression, "return Coefficient is (Value mod (Q + 1))"))
    result = subprocess.run(
        ["gnatprove", "-P", "library/cardano_contracts.gpr", "-u", source.name,
         f"--limit-subp={source.name}:{line}", "--prover=cvc5", "--checks-as-errors=on"],
        cwd=root, capture_output=True, text=True)
    log = result.stdout + result.stderr
    if result.returncode != 1 or "range check might fail" not in log or f"{source.name}:{line}:" not in log:
        raise SystemExit(log or "Negative proof control unexpectedly passed")
    print("GNATprove detected the out-of-range residue for modulus Q + 1")
