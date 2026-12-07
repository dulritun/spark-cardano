# SPDX-License-Identifier: Apache-2.0
# File: wire_context_check.py
# Abstract: Exercise the serialized spending wrapper and typed ledger queries on
#   synthetic V3 contexts that a real ledger would never construct.

import json
from pathlib import Path
import sys
import tempfile

from context_check import (BUYER, DEADLINE, EXAMPLE, NOTHING, OTHER, OWN, SCRIPT,
                           SELLER, Spend, apply_constants, bound, constr, context,
                           context_fields, output, run)


def wire_cases():
    fields, action, spending = context_fields(Spend())
    tx = constr(0, *fields)
    purpose = constr(1, *spending)
    valid = constr(0, tx, action, purpose)

    def with_field(index, data):
        changed = fields.copy()
        changed[index] = data
        return constr(0, constr(0, *changed), action, purpose)

    yield "complete context", valid, True
    yield "short outer context", constr(0, tx, action), False
    yield "unexpected purpose", constr(0, tx, action, constr(0, *spending)), False
    yield "wrong TxInfo tag", constr(0, constr(1, *fields), action, purpose), False
    for label, changed in [("short TxInfo", fields[:-1]), ("long TxInfo", fields + ["I 0"])]:
        yield label, constr(0, constr(0, *changed), action, purpose), False

    for label, ref in [("wrong ref kind", "I 1"),
                       ("short transaction id", constr(0, "B #01", "I 0")),
                       ("negative output index", constr(0, "B #" + "07" * 32, "I -1"))]:
        yield label, constr(0, tx, action, constr(1, ref, spending[1])), False
    bad_input = constr(0, "I 1", output(1, SCRIPT, NOTHING, 10_000_000, 1))
    yield "malformed ordinary input ref", with_field(0, f"List [{bad_input}]"), False
    yield "ordinary inputs wrong kind", with_field(0, OWN), False
    yield "short output", with_field(2, f"List [{constr(0, SELLER)}]"), False
    for label, signers in [("signers wrong kind", BUYER), ("signer wrong kind", "List [I 1]"),
                           ("signer wrong width", "List [B #01]")]:
        yield label, with_field(8, signers), False

    def upper(extended, closure):
        return with_field(7, constr(0, bound("*", 0), constr(0, extended, closure)))

    finite = constr(1, f"I {DEADLINE}")
    yield "invalid closure tag", upper(finite, constr(2)), False
    yield "extra closure field", upper(finite, constr(0, "I 0")), False
    yield "unknown extended bound", upper(constr(3), constr(0)), False
    yield "missing finite instant", upper(constr(1), constr(0)), False
    yield "wrong finite instant type", upper(constr(1, SELLER), constr(0)), False

    # The script receives one ledger context. Extra claims in the user's
    # datum or redeemer cannot fill in a missing required signer in TxInfo.
    no_signers = fields.copy()
    no_signers[8] = "List []"
    unsigned = constr(0, *no_signers)
    claimed = f"List [{BUYER}]"
    extra_data = constr(0, BUYER, SELLER, f"I {DEADLINE}", claimed)
    yield "signer in datum", constr(0, unsigned, action, constr(1, OWN, constr(0, extra_data))), False
    yield "signer in redeemer", constr(0, unsigned, constr(0, action, claimed), purpose), False
    yield "context in datum", constr(0, unsigned, action, constr(1, OWN, constr(0, valid))), False
    yield "context in redeemer", constr(0, unsigned, valid, purpose), False
    # The escrow does not read the fee. Context queries check the consumed
    # fields; the ledger establishes the validity of other fields.
    yield "unprojected fee", with_field(3, "List []"), True


def negated_payout_cases():
    for mode in ("single", "script-before", "script-after", "missing", "duplicate", "key-own"):
        yield mode, context(Spend(inputs=mode)), mode != "single"

    own = constr(0, OWN, output(1, SCRIPT, NOTHING, 10_000_000, 1))
    other_script = constr(0, OTHER, output(1, SCRIPT, NOTHING, 4_000_000, 0))
    address = constr(0, constr(0, BUYER), NOTHING)
    value = "Map [(B #, Map [(B #, I 4000000)])]"
    resolved = constr(0, address, value, constr(0), NOTHING)

    def with_inputs(*inputs):
        fields, action, spending = context_fields(Spend())
        fields[0] = f"List [{', '.join(inputs)}]"
        return constr(0, constr(0, *fields), action, constr(1, *spending))

    def funding_at(destination):
        return constr(0, OTHER, constr(0, destination, value, constr(0), NOTHING))

    # The two traversals must reject malformed fields even when negated.
    # None denotes a CEK error, distinguishable from either Boolean result.
    malformed = {
        "extra input field": constr(0, OTHER, resolved, NOTHING),
        "wrong reference tag": constr(0, constr(1, "B #" + "07" * 32, "I 1"), resolved),
        "short transaction id": constr(0, constr(0, "B #07", "I 1"), resolved),
        "negative output index": constr(0, constr(0, "B #" + "07" * 32, "I -1"), resolved),
        "short resolved output": constr(0, OTHER, constr(0, address, value, constr(0))),
        "long resolved output": constr(0, OTHER, constr(0, address, value, constr(0), NOTHING, NOTHING)),
        "missing stake field": funding_at(constr(0, constr(0, BUYER))),
        "unknown credential tag": funding_at(constr(0, constr(2, BUYER), NOTHING)),
        "extra credential field": funding_at(constr(0, constr(0, BUYER, BUYER), NOTHING)),
        "short credential hash": funding_at(constr(0, constr(0, "B #01"), NOTHING)),
    }
    for name, invalid in malformed.items():
        yield f"{name} before own", with_inputs(invalid, own), None
        yield f"{name} after own", with_inputs(own, invalid), None

    # Once another script rules out payout, an unread invalid suffix cannot
    # turn the query's Boolean False into a decoding error.
    yield "short circuit before own", with_inputs(other_script, "I 0", own), True
    yield "short circuit after own", with_inputs(own, other_script, "I 0"), True


def check(work):
    raw = work / "spending.uplc"
    envelope = run(work, "spc", "build", EXAMPLE / "escrow.gpr", "--entry", "Escrow",
                   "--target", "plutus-v3-spending").stdout
    run(work, "uplc", "convert", "--if", "hex", "--of", "textual", "-o", raw,
        source=json.loads(envelope)["cborHex"])
    count = 0
    for name, ledger_context, accepted in wire_cases():
        result = apply_constants(work, raw, f"data ({ledger_context})", version="1.1.0")
        if accepted:
            ok = result.returncode == 0 and result.stdout.strip() == "(con unit ())"
        else:
            ok = result.returncode == 1 and "The machine terminated because of an error" in result.stderr
        if not ok:
            raise RuntimeError(f"{name}: unexpected spending result {result}")
        count += 1

    # A Boolean query can be negated. A legitimate multi-script transaction
    # returns False for Pays_Own_Value_To so that its negation evaluates True.
    source = work / "unpaid.adb"
    source.write_text(
        "with Cardano.Contexts;\n"
        "function Unpaid (Key : Cardano.Contexts.Key_Hash; Action : Integer;\n"
        "                 Ctx : Cardano.Contexts.Spending_Context) return Boolean is\n"
        "begin\n   return not Cardano.Contexts.Pays_Own_Value_To (Ctx, Key);\nend Unpaid;\n",
        encoding="ascii")
    predicate = work / "unpaid.uplc"
    run(work, "spc", source, "-o", predicate)
    for name, ledger_context, expected in negated_payout_cases():
        result = apply_constants(work, predicate, "bytestring #" + "02" * 28, "integer 0",
                                 f"data ({ledger_context})")
        if expected is None:
            ok = result.returncode == 1 and "The machine terminated because of an error" in result.stderr
        else:
            ok = result.returncode == 0 and result.stdout.strip() == f"(con bool {expected})"
        if not ok:
            raise RuntimeError(f"{name}: unexpected negated payout result {result}")
        count += 1
    print(f"{count} serialized spending context and raw Boolean query cases passed.")


if __name__ == "__main__":
    try:
        with tempfile.TemporaryDirectory(prefix="spc-m5-wire-") as directory:
            check(Path(directory))
    except (OSError, ValueError, RuntimeError) as error:
        sys.exit(str(error))
