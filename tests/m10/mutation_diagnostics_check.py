# SPDX-License-Identifier: Apache-2.0
# File: mutation_diagnostics_check.py
# Abstract: Verify that inconclusive proofs and unrelated symbolic diagnoses
#   cannot satisfy a settlement mutation control.

import unittest
from unittest.mock import patch

from settlement_check import SettlementViolation, check_mutation
from target_check import Inconclusive, parse


def program(term):
    return parse(f"(program 1.1.0 (lam ctx {term}))")


class MutationDiagnostics(unittest.TestCase):
    def test_unsupported_operation_fails(self):
        with self.assertRaisesRegex(Inconclusive, "unmodeled UPLC term"):
            check_mutation(program("(builtin unexpected)"), 1, "deadline", "script returned in forbidden domain")

    def test_missing_induction_fails(self):
        with self.assertRaisesRegex(Inconclusive, "missing list induction"):
            check_mutation(program("(error)"), 1, "deadline", "script returned in forbidden domain")

    def test_checker_limit_fails(self):
        with patch("target_check.MAX_STEPS", 0), self.assertRaisesRegex(Inconclusive, "step limit"):
            check_mutation(program("(con unit ())"), 0, "deadline", "script returned in forbidden domain")

    def test_different_violation_reason_fails(self):
        with self.assertRaisesRegex(ValueError, "unexpected settlement mutation result"):
            check_mutation(program("(con unit ())"), 0, "payout", "outputs walker returned true")

    def test_different_action_or_property_fails(self):
        reason = "script returned in forbidden domain"
        for reported in [(0, "payout"), (1, "deadline")]:
            violation = SettlementViolation(*reported, reason)
            with self.subTest(reported=reported), patch("settlement_check.prove_case", side_effect=violation):
                with self.assertRaisesRegex(ValueError, "unexpected settlement mutation result"):
                    check_mutation(program("(con unit ())"), 0, "deadline", reason)


if __name__ == "__main__":
    unittest.main()
