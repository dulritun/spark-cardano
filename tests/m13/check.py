# SPDX-License-Identifier: Apache-2.0
# File: check.py
# Abstract: Compare the serialized Hydra verifier with every exported native
# decision and check that ordinary targets still reject this operation.

from pathlib import Path
import json
import subprocess
import sys

sys.path.insert(0, "compiler")
from plutus_envelope import pinned_uplc_version

pinned_uplc_version()
build = Path("build/m13")
build.mkdir(exist_ok=True)
generated = subprocess.check_output([sys.executable, "scripts/generate-ml-dsa"])
if generated != Path("compiler/ada/compiler-ml_dsa.ads").read_bytes():
    raise ValueError("Regenerate Compiler.ML_DSA")


def compile_unit(unit, target):
    return subprocess.check_output(["scripts/spc", f"tests/m13/{unit}.adb", "--target", target], text=True)


for target in ["uplc","cip57","plutus-v3-spending"]:
    result = subprocess.run(["scripts/spc", "tests/m13/verify.adb", "--target",target],
                            capture_output=True, text=True)
    if not result.returncode or "ML-DSA-44 requires a Hydra target" not in result.stderr:
        raise ValueError((target,result.stderr))
release = compile_unit("authorize", "hydra-release")
(build/"authorize.plutus").write_text(release)
print("Release bytes",len(bytes.fromhex(json.loads(release)["cborHex"])))
term = compile_unit("verify","hydra-uplc")
flat = subprocess.check_output(["uplc","convert","--if","textual","--of","flat"],input=term.encode())
decoded = subprocess.check_output(["uplc","convert","--if","flat","--of","textual"],input=flat).decode()
body = decoded.split("1.1.0",1)[1].strip()[:-1]
expected = json.loads(Path("build/m11/expected.json").read_text())
cases = json.loads(Path("build/m11/cases.json").read_text())["cases"]
if len(cases) != 86 or len(expected) != 86:
    raise ValueError("Run the M11 export first")
for case in cases:
    args = " ".join("(con bytestring #"+x["bytes"]+")" for x in case["args"])
    program = "(program 1.1.0 ["+body+" "+args+"])"
    result = subprocess.check_output(["uplc","evaluate","-R","1000000000000:3000000000"],
                                     input=program,text=True)
    want = expected.pop(case["id"])
    if result.splitlines()[0] != f"(con bool {want})":
        raise ValueError((case["id"],want,result[:120]))
print("All 86 serialized UPLC decisions match native SPARK")

subprocess.run([sys.executable, "tests/m13/release_check.py"],check=True)
