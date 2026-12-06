# SPDX-License-Identifier: Apache-2.0
# File: multi_purpose.py
# Abstract: Exercise one issuer-controlled script in all six Conway roles and
#   measure the execution budget of its accepted transaction in each role.

PROJECT = "../contracts.gpr"
ENTRY = "Approve_Multiple"
PURPOSE = "multi"
ISSUER = "11" * 28
PARAMETERS = [ISSUER]

# The Conway ScriptInfo constructor determines the action expected on chain.
ROLES = ("mint", "spend", "withdraw", "certify", "vote", "propose")
BENCHMARKS = {role: [role, action, True] for action, role in enumerate(ROLES)}
EXAMPLES = [sample for action, role in enumerate(ROLES)
            for sample in ([role, action, True], [role, action, False], [role, action + 1, True])]


def generate(rng):
    return [rng.choice(ROLES), rng.randrange(len(ROLES) + 1), rng.choice([True, False])]


def shrink(sample):
    role, action, signed = sample
    if action:
        yield [role, 0, signed]
    if signed:
        yield [role, action, False]


def transaction(sample):
    role, action, signed = sample
    accepted = signed and action == ROLES.index(role)
    return {"purpose": role, "redeemer": {"int": action}, "signers": [ISSUER] if signed else [],
            "expected": "accepted" if accepted else "rejected"}
