# SPDX-License-Identifier: Apache-2.0
# File: check_shake.py
# Abstract: Compare native SHAKE output with Python's independent hashlib implementation.

import hashlib
import subprocess

algorithms = {"SHAKE128": hashlib.shake_128, "SHAKE256": hashlib.shake_256}
lengths = (0, 1, 135, 136, 137, 167, 168, 169, 271, 272, 273, 335, 336, 337, 513)
pending = {(name, size) for name in algorithms for size in lengths}
message = bytes(range(256)) * 3
output = subprocess.check_output(["build/m11/check_shake"], text=True)
for line in output.splitlines():
    name, length, digest = line.split()
    size = int(length)
    pending.remove((name, size))
    if algorithms[name](message[:size]).hexdigest(513) != digest:
        raise SystemExit(f"{name} mismatch for {size} bytes")
if pending:
    raise SystemExit(f"Missing cases {pending}")
print(f"Passed {len(algorithms) * len(lengths)} SHAKE comparisons")
