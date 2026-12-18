#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# File: examples/lms/build.sh
# Abstract: Compile the SPARK entry, serialize it with Plutus and build
#   the independent native verifier for the paired experiment.

set -eu
cd "$(dirname "$0")/../.."
mkdir -p build/lms
alr -n exec -- spc examples/lms/hss_verify.adb -o build/lms/verify.uplc
uplc convert --if textual -i build/lms/verify.uplc --of flat -o build/lms/verify.flat
python3 - <<'PY'
from hashlib import sha256
from pathlib import Path
flat = Path("build/lms/verify.flat").read_bytes()
Path("build/lms/verify.flat.hex").write_text(flat.hex())
print(f"SPARK LMS: {len(flat)} Flat bytes, sha256 {sha256(flat).hexdigest()}")
PY
alr -n exec -- gprbuild -p -P examples/lms/native/lms_native.gpr
