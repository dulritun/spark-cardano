# SPDX-License-Identifier: Apache-2.0
# File: escrow_data_cases.py
# Abstract: Supply shared typed and malformed inputs for the escrow-data policy.

BUYER = "a1" * 28
SELLER = "a1" * 27 + "b2"
DEADLINE = 1_800_000_000_000
AMOUNT = 3_000_000_000


def constructor(tag, *fields):
    return {"constructor": tag, "fields": list(fields)}


def datum(buyer=BUYER, seller=SELLER, deadline=DEADLINE, kind=0, minimum=AMOUNT):
    optional = constructor(0) if minimum is None else constructor(1, {"int": minimum})
    terms = constructor(0, optional) if kind == 0 else constructor(1)
    return constructor(0, {"bytes": buyer}, {"bytes": seller}, {"int": deadline}, terms)


# Each row supplies native typed arguments, the action ordinal, and the policy result.
POLICY_CASES = (
    ("release", BUYER, SELLER, DEADLINE, 0, AMOUNT, 0, True),
    ("refund", BUYER, SELLER, DEADLINE, 1, None, 1, True),
    ("refund action with release datum", BUYER, SELLER, DEADLINE, 0, AMOUNT, 1, False),
    ("release action with refund datum", BUYER, SELLER, DEADLINE, 1, None, 0, False),
    ("release minimum absent", BUYER, SELLER, DEADLINE, 0, None, 0, False),
    ("zero minimum", BUYER, SELLER, DEADLINE, 0, 0, 0, False),
    ("negative minimum", BUYER, SELLER, DEADLINE, 0, -AMOUNT, 0, False),
    ("nonpositive deadline", BUYER, SELLER, 0, 1, None, 1, False),
    ("negative deadline", BUYER, SELLER, -1, 0, AMOUNT, 0, False),
    ("matching key hashes", SELLER, SELLER, DEADLINE, 0, AMOUNT, 0, False),
    ("zero bytes are valid", "00" * 28, "00" * 27 + "01", 1, 0, 1, 0, True),
    ("wide positive values", SELLER, BUYER, 2**100, 0, 2**110, 0, True),
)


def wire_cases():
    fields = datum()["fields"]
    for name, value in (
        ("empty buyer", datum(buyer="")),
        ("27-byte buyer", datum(buyer=BUYER[:-2])),
        ("29-byte seller", datum(seller=SELLER + "00")),
        ("integer buyer", constructor(0, {"int": 1}, *fields[1:])),
        ("noninteger deadline", constructor(0, *fields[:2], {"bytes": "00"}, fields[3])),
        ("wrong outer tag", constructor(1, *fields)),
        ("missing terms", constructor(0, *fields[:3])),
        ("trailing outer field", constructor(0, *fields, {"int": 0})),
        ("integer terms", constructor(0, *fields[:3], {"int": 0})),
        ("unknown terms tag", constructor(0, *fields[:3], constructor(2))),
        ("release missing option", constructor(0, *fields[:3], constructor(0))),
        ("release trailing field", constructor(0, *fields[:3], constructor(0, constructor(0), {"int": 0}))),
        ("refund with release payload", constructor(0, *fields[:3], constructor(1, constructor(1, {"int": 3})))),
        ("wrong option tag", constructor(0, *fields[:3], constructor(0, constructor(2)))),
        ("some missing amount", constructor(0, *fields[:3], constructor(0, constructor(1)))),
        ("some with extra amount", constructor(0, *fields[:3],
                                              constructor(0, constructor(1, {"int": 1}, {"int": 2})))),
        ("none with amount", constructor(0, *fields[:3], constructor(0, constructor(0, {"int": 1})))),
        ("some amount is bytes", constructor(0, *fields[:3], constructor(0, constructor(1, {"bytes": "01"})))),
        ("datum is a byte string", {"bytes": BUYER}),
        ("missing datum", None),
    ):
        # Test the correctly matched action for malformed refund terms.
        yield name, value, {"int": 1 if name == "refund with release payload" else 0}
    for name, action in (("negative action", {"int": -1}), ("unknown action", {"int": 2}),
                         ("large action", {"int": 2**100}), ("constructor action", constructor(0)),
                         ("byte action", {"bytes": "00"})):
        yield name, datum(), action


def ledger_cases():
    for name, buyer, seller, deadline, kind, minimum, action, expected in POLICY_CASES:
        yield name, "spend", datum(buyer, seller, deadline, kind, minimum), {"int": action}, expected
    for name, malformed, action in wire_cases():
        yield name, "spend", malformed, action, False
    yield "minting purpose", "mint", None, {"int": 0}, False
