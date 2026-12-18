# SPDX-License-Identifier: Apache-2.0
# File: boolean_case_check.py
# Abstract: Check V3 Boolean case lowering, branch laziness and overflow failures.

from pathlib import Path
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parent))
from typed_output_check import ledger, wire_list
from mint_context_check import ROOT, decode, evaluate_wire, run

SOURCE = ROOT / 'tests/m6/boolean_case_validator.adb'

with tempfile.TemporaryDirectory() as temp:
    work = Path(temp)
    envelope = run(work, ROOT / 'scripts/spc', SOURCE, '--target', 'plutus-v3-spending').stdout
    wire = decode(work, envelope)
    for datum, action, accepted in [
        (0, 0, True), (1, 0, False),
        (2**31 - 1, 0, False), (2**31 - 1, 1, True),
        (-2, 2, True), (-1, 2, False), (1, 2, True),
        (2**31 - 1, 2, False), (0, 3, False),
    ]:
        evaluate_wire(work, wire, ledger(wire_list(), action, datum=f'I {datum}'), accepted)
print('9 serialized Boolean case decisions matched, including lazy and overflow paths')
