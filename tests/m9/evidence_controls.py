#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# File: evidence_controls.py
# Abstract: Check that changed release data and false publication claims
#   fail verification even when a modified CSV digest is refreshed.

import csv
import json
from pathlib import Path
import shutil
import tempfile
import unittest

from verify_portfolio import PUBLIC, REFERENCE, digest, verify


class EvidenceControls(unittest.TestCase):
    def setUp(self):
        self.work = tempfile.TemporaryDirectory(prefix="spc-m9-controls-")
        self.addCleanup(self.work.cleanup)
        self.tables = Path(self.work.name) / "tables"
        shutil.copytree(PUBLIC, self.tables)

    def change_row(self, name, field, value, update_hash=True, index=0):
        path = self.tables / name
        with path.open(newline="") as stream:
            rows = list(csv.DictReader(stream))
        rows[index][field] = value
        with path.open("w", newline="") as stream:
            writer = csv.DictWriter(stream, fieldnames=rows[0], lineterminator="\n")
            writer.writeheader()
            writer.writerows(rows)
        if update_hash:
            manifest = self.tables / "evidence.json"
            contents = json.loads(manifest.read_bytes())
            contents["publishedTableSha256"][name] = digest(path)
            manifest.write_text(json.dumps(contents))

    def test_raw_table_digest(self):
        self.change_row("outcomes.csv", "case", "changed label", update_hash=False)
        with self.assertRaisesRegex(ValueError, "digest differs"):
            verify(self.tables)

    def test_disagreeing_aiken_decision(self):
        self.change_row("outcomes.csv", "aiken_actual", "rejected")
        with self.assertRaisesRegex(ValueError, "incorrect aiken decision"):
            verify(self.tables)

    def test_paired_cost_disagrees_with_raw_projection(self):
        self.change_row("outcomes.csv", "spark_steps", "9000000")
        with self.assertRaisesRegex(ValueError, "raw outcome projection differs"):
            verify(self.tables)

    def test_raw_receipt_digest(self):
        receipts = Path(self.work.name) / "receipts"
        receipts.mkdir()
        manifest = json.loads((self.tables / "evidence.json").read_bytes())
        for name in manifest["suites"]:
            (receipts / (name + ".json")).write_text("{}")
        with self.assertRaisesRegex(ValueError, "raw receipt differs"):
            verify(self.tables, receipts=receipts)

    def test_exhausted_budget(self):
        self.change_row("outcomes.csv", "spark_steps", "10000000001")
        with self.assertRaisesRegex(ValueError, "protocol limit"):
            verify(self.tables)

    def test_non_escrow_artifact(self):
        self.change_row("scripts.csv", "aiken_hash", "aa" * 28)
        with self.assertRaisesRegex(ValueError, "aiken_hash differs"):
            verify(self.tables)

    def test_duplicate_scaling_input(self):
        self.change_row("escrow-costs.csv", "funding_inputs", "1", index=1)
        with self.assertRaisesRegex(ValueError, "scaling shape differs"):
            verify(self.tables)

    def test_aiken_scaling_cost(self):
        self.change_row("escrow-costs.csv", "aiken_memory", "1")
        with self.assertRaisesRegex(ValueError, "published escrow table differs"):
            verify(self.tables)

    def test_frozen_aiken_envelope(self):
        ref = Path(self.work.name) / "reference.plutus"
        ref.write_bytes(REFERENCE.read_bytes() + b" ")
        with self.assertRaisesRegex(ValueError, "envelope digest differs"):
            verify(self.tables, ref)

    def test_false_publication_claim(self):
        readme = self.tables / "README.md"
        readme.write_text(readme.read_text().replace("accepted 92 cases", "accepted 93 cases"))
        with self.assertRaisesRegex(ValueError, "published portfolio summary"):
            verify(self.tables)


if __name__ == "__main__":
    unittest.main()
