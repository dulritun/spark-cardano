# SPDX-License-Identifier: Apache-2.0
# File: payment_cases.py
# Abstract: Specify independent policy and wire-format outcomes for the payment datum.

AMOUNT = 3_000_000_000
DEADLINE = 1_800_000_000_000


def record(*fields, tag=0):
    return {"constructor": tag, "fields": [{"int": f} if isinstance(f, int) else f for f in fields]}


# Native Ada constructs typed records. The wire-format cases below also cover
# values that cannot inhabit the Ada type.
POLICY_CASES = (
    ("exact terms", AMOUNT, DEADLINE, AMOUNT, True),
    ("wrong amount", AMOUNT, DEADLINE, AMOUNT - 1, False),
    ("earlier deadline", AMOUNT, DEADLINE - 1, AMOUNT, False),
    ("later deadline", AMOUNT, DEADLINE + 1, AMOUNT, True),
    ("swapped fields", DEADLINE, AMOUNT, AMOUNT, False),
    ("wide amount", 2**140, DEADLINE, 2**140, True),
    ("wide deadline", AMOUNT, 2**140, AMOUNT, True),
)

WIRE_CASES = (
    ("wrong tag", record(AMOUNT, DEADLINE, tag=1)),
    ("empty fields", record()),
    ("missing deadline", record(AMOUNT)),
    ("extra field", record(AMOUNT, DEADLINE, 0)),
    ("byte-string amount", record({"bytes": "01"}, DEADLINE)),
    ("list deadline", record(AMOUNT, {"list": []})),
    ("integer datum", {"int": AMOUNT}),
    ("list datum", {"list": [{"int": AMOUNT}, {"int": DEADLINE}]}),
    ("absent datum", None),
)


def ledger_cases():
    for name, amount, deadline, requested, expected in POLICY_CASES:
        yield name, record(amount, deadline), {"int": requested}, expected
    for name, datum in WIRE_CASES:
        yield name, datum, {"int": AMOUNT}, False
    yield "non-integer redeemer", record(AMOUNT, DEADLINE), {"bytes": "01"}, False
