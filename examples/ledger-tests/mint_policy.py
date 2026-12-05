# SPDX-License-Identifier: Apache-2.0
# File: mint_policy.py
# Abstract: Specify generated and example transactions for the issuer-controlled
#   token and measure successful mint and burn costs under the Conway profile.

PROJECT = "../minting/minting.gpr"
ENTRY = "Issued_Token"
PURPOSE = "mint"
ISSUER = "11" * 28
TOKEN = "535043"
PARAMETERS = [ISSUER, TOKEN]

# Each sample gives the redeemer, signed quantity and number of unrelated keys
# preceding the issuer (-1 omits it). All keys are synthetic test fixtures.
EXAMPLES = [[0, 1, 0], [1, -1, 0], [0, 1, -1], [1, 1, 0]]
BENCHMARKS = {"mint": [0, 1, 0], "burn": [1, -1, 0], "mint-six-signers": [0, 1, 5]}


def generate(rng):
    return [rng.choice([0, 1, 2]), rng.choice([-4, -2, -1, 1, 2, 4]), rng.randint(-1, 5)]


def shrink(sample):
    for i, value in enumerate(sample):
        for smaller in (0, -1, 1):
            if abs(smaller) < abs(value) and (i != 1 or smaller != 0):
                yield sample[:i] + [smaller] + sample[i + 1:]


def transaction(sample):
    action, amount, others = sample
    # The ledger sorts required signers. Distinct small hashes precede ISSUER.
    hashes = [f"{i:056x}" for i in range(max(0, others))]
    if others >= 0:
        hashes.append(ISSUER)
    valid = others >= 0 and (action, amount) in ((0, 1), (1, -1))
    return {"redeemer": {"int": action}, "quantity": amount, "asset_name": TOKEN, "signers": hashes,
            "expected": "accepted" if valid else "rejected"}
