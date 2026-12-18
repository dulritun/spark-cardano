# SPDX-License-Identifier: Apache-2.0
# File: lms_check.py
# Abstract: Compare native and Plutus LMS decisions on fixed valid and rejected vectors.

import json
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'tests/m2'))
from uplc_tools import apply_constants

cases = json.loads((ROOT / 'tests/m6/lms_vectors.json').read_text())['cases']
expected = {'salted.0': 880, 'index.0': 0, 'mutation.0': -1,
            'header.0': -1, 'shape.0': -1,
            'index.3': 1023, 'range.0': -1}
lines = ''.join(f"{c['pk']} {c['msg']} {c['sig']}\n" for c in cases)
native = subprocess.run([ROOT / 'bin/lms_native'], input=lines, text=True,
                        capture_output=True, check=True)
assert [int(x) for x in native.stdout.splitlines()] == [expected[c['id']] for c in cases]
with tempfile.TemporaryDirectory() as directory:
    work = Path(directory)
    program = work / 'verify.uplc'
    subprocess.run(['uplc', 'convert', '--if', 'flat', '-i',
                    str(ROOT / 'build/lms/verify.flat'), '--of', 'textual',
                    '-o', str(program)], check=True)
    for c in cases:
        result = apply_constants(work, program, *(f'data (B #{c[k]})' for k in ('pk', 'msg', 'sig')),
                                 version='1.1.0')
        assert result.returncode == 0 and result.stdout.strip() == f'(con integer {expected[c["id"]]})', (c['id'], result)
print(f'{len(cases)} native and UPLC LMS decisions matched')
