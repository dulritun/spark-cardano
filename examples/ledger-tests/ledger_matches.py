# SPDX-License-Identifier: Apache-2.0
# File: ledger_matches.py
# Abstract: Compare the ledger integer equality contract with an independent
#   spending rule across generated values, including arbitrary-precision inputs.

PROJECT = "../../tests/m2/contracts.gpr"
ENTRY = "Ledger_Matches"
EXAMPLES = [[0, 0], [-1, 0], [2**90, 2**90]]
BENCHMARKS = {"zero": [0, 0], "96-bit": [2**95, 2**95], "256-bit": [2**255, 2**255]}


def generate(rng):
    amount = rng.choice([-1, 1]) * rng.getrandbits(rng.randint(0, 256))
    return [amount, amount + rng.choice([-1, 0, 1])]


def shrink(sample):
    left, right = sample
    # Preserve equality while trying zero first. Shrink unequal arguments
    # independently so a failure can isolate which coordinate matters.
    if left == right and left:
        yield [0, 0]
    for i, n in enumerate(sample):
        if n:
            yield sample[:i] + [0] + sample[i + 1:]
            yield sample[:i] + [1 if n > 0 else -1] + sample[i + 1:]


def transaction(sample):
    datum, redeemer = sample
    return {"datum": {"int": datum}, "redeemer": {"int": redeemer},
            "expected": "accepted" if datum == redeemer else "rejected"}
