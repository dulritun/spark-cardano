# SPDX-License-Identifier: Apache-2.0
# File: context_examples.py
# Abstract: Build valid and malformed V3 script contexts for spending tests.

"""Supplement the ledger-generated contexts with malformed Plutus Data arguments."""


def constr(tag, *fields):
    return f"Constr {tag} [{', '.join(fields)}]"


def contexts(script_hash):
    # Constructor indexes and field order come from plutus-ledger-api 1.73.0.0,
    # V3.Contexts, V3.Tx and V2.Tx. Datum and Redeemer use their underlying Data.
    datum = "I 7"
    redeemer = "I 7"
    nothing = constr(1)
    ref = constr(0, "B #" + "11" * 32, "I 0")
    purpose = constr(1, ref)
    just_datum = constr(0, datum)
    spending = constr(1, ref, just_datum)
    input_address = constr(0, constr(1, "B #" + script_hash), nothing)
    output_address = constr(0, constr(0, "B #" + "22" * 28), nothing)
    input_value = "Map [(B #, Map [(B #, I 5000000)])]"
    output_value = "Map [(B #, Map [(B #, I 4800000)])]"
    spent = constr(0, input_address, input_value, constr(2, datum), nothing)
    paid = constr(0, output_address, output_value, constr(0), nothing)
    interval = constr(0, constr(0, constr(0), constr(1)), constr(0, constr(2), constr(1)))
    tx_info = constr(
        0, f"List [{constr(0, ref, spent)}]", "List []", f"List [{paid}]",
        "I 200000", "Map []", "List []", "Map []", interval, "List []",
        f"Map [({purpose}, {redeemer})]", "Map []", "B #" + "33" * 32,
        "Map []", "List []", nothing, nothing,
    )
    return {
        "well-formed spending context": (constr(0, tx_info, redeemer, spending), True),
        "non-constructor context": ("List []", False),
        "wrong context constructor": (constr(2, tx_info, redeemer, spending), False),
        "short context": (constr(0, tx_info, redeemer), False),
        "long context": (constr(0, tx_info, redeemer, spending, datum), False),
        "short spending info": (constr(0, tx_info, redeemer, constr(1, ref)), False),
        "long spending info": (constr(0, tx_info, redeemer, constr(1, ref, just_datum, datum)), False),
        "empty Just": (constr(0, tx_info, redeemer, constr(1, ref, constr(0))), False),
        "long Just": (constr(0, tx_info, redeemer, constr(1, ref, constr(0, datum, datum))), False),
    }
