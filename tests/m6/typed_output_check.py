# SPDX-License-Identifier: Apache-2.0
# File: typed_output_check.py
# Abstract: Check native and serialized lookup of newly created Conway outputs
#   for spending and minting scripts, including malformed and unused outputs.

import json
from pathlib import Path
import sys
import tempfile

from mint_context_check import ROOT, apply_constants, constr, decode, evaluate_wire, run

sys.path.insert(0, str(ROOT / "tests/m5"))
from context_check import BUYER, NOTHING, OWN, SCRIPT, SELLER, Spend, context_fields, output


def ledger(outputs, index, *, datum=BUYER, minting=False):
    fields, _, _ = context_fields(Spend())
    fields[2] = outputs
    purpose = constr(0, SCRIPT) if minting else constr(1, OWN, constr(0, datum))
    return constr(0, constr(0, *fields), f"I {index}", purpose)


def wire_list(*items):
    return "List [" + ", ".join(items) + "]"


def payout(amount=5_000_000, credential=0, key=BUYER, stake=NOTHING):
    return output(credential, key, stake, amount, 0)


def spending_cases():
    exact = payout()
    rich = payout(9_000_000)
    short = payout(4_999_999)
    yield "first output", wire_list(exact, short), 0, True
    yield "short selected after rich sibling", wire_list(rich, short), 1, False
    yield "short selected before rich sibling", wire_list(short, rich), 0, False
    yield "late output", wire_list(short, short, exact), 2, True
    yield "wrong recipient", wire_list(payout(key=SELLER), exact), 0, False
    yield "script with matching hash", wire_list(payout(credential=1)), 0, False
    yield "stake component", wire_list(payout(stake=constr(0, constr(0, constr(0, SELLER))))), 0, True
    yield "wide lovelace", wire_list(payout(2**80)), 0, True
    yield "empty outputs", wire_list(), 0, None
    yield "negative index", wire_list(exact), -1, None
    yield "one past end", wire_list(exact, exact), 2, None
    yield "largest Integer", wire_list(exact), 2**31 - 1, None
    yield "smallest Integer", wire_list(exact), -(2**31), None
    yield "outputs wrong kind", "Map []", 0, None
    yield "malformed skipped output before match", wire_list("I 1", exact), 1, True
    yield "malformed skipped output after match", wire_list(exact, "I 1"), 0, True
    yield "malformed selected output", wire_list("I 1", exact), 0, None
    yield "invalid credential kind", wire_list(payout(credential=2)), 0, None
    yield "short hash", wire_list(payout(key="B #00")), 0, None
    yield "malformed stake", wire_list(payout(stake=constr(2))), 0, None
    yield "negative lovelace", wire_list(payout(-1)), 0, None
    address = constr(0, constr(0, BUYER), NOTHING)
    coin = "Map [(B #, I 5000000)]"
    for label, value in [
        ("missing ADA policy", "Map []"),
        ("missing ADA name", "Map [(B #, Map [])]"),
        ("duplicate ADA policy", f"Map [(B #, {coin}), (B #, {coin})]"),
        ("wrong ADA quantity type", "Map [(B #, Map [(B #, B #00)])]"),
    ]:
        yield label, wire_list(constr(0, address, value, constr(0), NOTHING)), 0, None


def check_spending(work):
    build = [ROOT / "scripts/spc", "build", ROOT / "examples/transaction/transaction.gpr", "--entry", "Minimum_Payout"]
    raw = work / "minimum_payout.uplc"
    run(work, *build, "-o", raw)
    envelope = run(work, *build, "--target", "plutus-v3-spending").stdout
    blueprint = json.loads(run(work, *build, "--target", "cip57").stdout)
    validator, = blueprint["validators"]
    assert validator["compiledCode"] == json.loads(envelope)["cborHex"] and "parameters" not in validator
    datum_ref = validator["datum"]["schema"]["$ref"]
    assert datum_ref.startswith("#/definitions/")
    assert blueprint["definitions"][datum_ref.removeprefix("#/definitions/")] == {
        "dataType": "bytes", "minLength": 28, "maxLength": 28,
    }
    wire = decode(work, envelope)
    for label, outputs, index, expected in spending_cases():
        context = ledger(outputs, index)
        result = apply_constants(work, raw, "bytestring " + BUYER.removeprefix("B "), f"integer {index}", f"data ({context})")
        if expected is None:
            ok = result.returncode == 1 and "machine terminated because of an error" in result.stderr
        else:
            ok = result.returncode == 0 and result.stdout.strip() == f"(con bool {expected})"
        if not ok:
            raise RuntimeError(f"{label}: expected {expected}, got {result.stdout} {result.stderr}")
        evaluate_wire(work, wire, context, expected is True)
    for datum in ["I 0", "B #" + "01" * 27, "B #" + "01" * 29]:
        evaluate_wire(work, wire, ledger(wire_list(payout()), 0, datum=datum), False)
    evaluate_wire(work, wire, ledger(wire_list(payout()), 2**31), False)
    evaluate_wire(work, wire, ledger(wire_list(payout()), 0, minting=True), False)


def check_input_and_output(work):
    source = work / "matching_payout.adb"
    source.write_text("""with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;
with Cardano.Contexts;
with Cardano.Transactions;
function Matching_Payout (D, R : Integer; Ctx : Cardano.Contexts.Spending_Context) return Boolean is
   Deposit : constant Cardano.Transactions.Transaction_Input :=
     Cardano.Transactions.Input_At (Ctx, Cardano.Transactions.Own_Reference (Ctx));
   Payout : constant Cardano.Transactions.Transaction_Output := Cardano.Transactions.Output_At (Ctx, R);
begin
   return D = 0 and then Deposit.Resolved.Lovelace = Payout.Lovelace;
end Matching_Payout;
""")
    wire = decode(work, run(work, ROOT / "scripts/spc", source, "--target", "plutus-v3-spending").stdout)
    # context_fields gives the spending input 10 ADA. Only output one returns it.
    outputs = wire_list(payout(9_999_999), payout(10_000_000))
    for index, expected in [(0, False), (1, True), (2, False)]:
        evaluate_wire(work, wire, ledger(outputs, index, datum="I 0"), expected)


def check_stake_reference(work):
    from typed_input_wire import ledger as inputs, output as resolved

    source = ROOT / "examples/transaction/enterprise_payout.adb"
    wire = decode(work, run(work, ROOT / "scripts/spc", source, "--target", "plutus-v3-spending").stdout)
    key = constr(0, constr(0, constr(0, SELLER)))
    script = constr(0, constr(0, constr(1, SELLER)))
    pointer = constr(0, constr(1, "I 1", "I 0", "I 2"))
    malformed = [constr(0, constr(0, constr(0, "B #01"))),
                 constr(0, constr(1, "I -1", "I 0", "I 2")), constr(2)]
    for item, expected in [
        (payout(), True), (payout(credential=1), False), (payout(key=SELLER), False),
        (payout(4_999_999), False), *[(payout(stake=s), False) for s in [key, script, pointer, *malformed]],
    ]:
        evaluate_wire(work, wire, ledger(wire_list(item), 0), expected)

    source = ROOT / "tests/m6/stake_matches.adb"
    wire = decode(work, run(work, ROOT / "scripts/spc", source, "--target", "plutus-v3-spending").stdout)
    for mode, stake in enumerate([key, script, pointer, NOTHING]):
        outputs = wire_list(payout(stake=stake))
        for selector in range(4):
            evaluate_wire(work, wire, ledger(outputs, selector, datum=SELLER), selector == mode)
        if mode < 2:
            evaluate_wire(work, wire, ledger(outputs, mode, datum=BUYER), False)
    for coords in [(2, 0, 2), (1, 1, 2), (1, 0, 3), (2**64, 0, 2)]:
        stake = constr(0, constr(1, *(f"I {i}" for i in coords)))
        evaluate_wire(work, wire, ledger(wire_list(payout(stake=stake)), 2, datum=SELLER), False)
    for stake in [*malformed, constr(0, constr(0, constr(2, SELLER))),
                  constr(0, constr(0, constr(1, SELLER, SELLER)))]:
        evaluate_wire(work, wire, ledger(wire_list(payout(stake=stake)), 3), False)

    # Positive tests for both producers. A malformed stake must fail before projection.
    for mint in (False, True):
        entry = work / "has_stake.adb"
        formals = ("R : Integer; Ctx : Cardano.Contexts.Minting_Context" if mint else
                   "D, R : Integer; Ctx : Cardano.Contexts.Spending_Context")
        selected = ("Cardano.Transactions.Output_At (Ctx, R)" if mint else
                    "Cardano.Transactions.Input_At (Ctx, Cardano.Transactions.Own_Reference (Ctx)).Resolved")
        entry.write_text(f"""with Cardano.Contexts; with Cardano.Transactions;
function Has_Stake ({formals}) return Boolean is
begin
   return {selected}.Address.Has_Stake_Reference;
end Has_Stake;
""")
        target = "plutus-v3-minting" if mint else "plutus-v3-spending"
        wire = decode(work, run(work, ROOT / "scripts/spc", entry, "--target", target).stdout)
        for stake in [NOTHING, key, script, pointer, *malformed]:
            addr = constr(0, constr(0, BUYER), stake)
            ctx = (ledger(wire_list(payout(stake=stake)), 0, minting=True) if mint else
                   inputs([constr(0, OWN, resolved(addr))]))
            evaluate_wire(work, wire, ctx, stake in (key, script, pointer))

        # Force the hash without a guard. Absent references and pointers
        # must fail rather than produce a placeholder credential.
        entry.write_text(entry.read_text().replace(".Has_Stake_Reference;", ".Stake_Hash'Length = 28;"))
        wire = decode(work, run(work, ROOT / "scripts/spc", entry, "--target", target).stdout)
        for stake in [NOTHING, key, script, pointer]:
            addr = constr(0, constr(0, BUYER), stake)
            ctx = (ledger(wire_list(payout(stake=stake)), 0, minting=True) if mint else
                   inputs([constr(0, OWN, resolved(addr))]))
            evaluate_wire(work, wire, ctx, stake in (key, script))

        # Force an unguarded coordinate on both input and output views.
        entry.write_text("with Ada.Numerics.Big_Numbers.Big_Integers; use Ada.Numerics.Big_Numbers.Big_Integers;\n"
                         + entry.read_text().replace(".Stake_Hash'Length = 28;", ".Stake_Transaction_Index = 0;"))
        wire = decode(work, run(work, ROOT / "scripts/spc", entry, "--target", target).stdout)
        for stake in [NOTHING, key, script, pointer]:
            addr = constr(0, constr(0, BUYER), stake)
            ctx = (ledger(wire_list(payout(stake=stake)), 0, minting=True) if mint else
                   inputs([constr(0, OWN, resolved(addr))]))
            evaluate_wire(work, wire, ctx, stake == pointer)


def check_minting(work):
    # A minting author can inspect a selected output or short-circuit the lookup.
    source = work / "mint_payout.adb"
    source.write_text("""with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;
with Cardano.Contexts;
with Cardano.Transactions;
function Mint_Payout (Index : Integer; Ctx : Cardano.Contexts.Minting_Context) return Boolean is
begin
   return Index = -1 or else Cardano.Transactions.Output_At (Ctx, Index).Lovelace = 5_000_000;
end Mint_Payout;
""")
    wire = decode(work, run(work, ROOT / "scripts/spc", source, "--target", "plutus-v3-minting").stdout)
    outputs = wire_list(payout(9_000_000), payout())
    for items, index, expected in [
        (outputs, 0, False), (outputs, 1, True), (outputs, 2, False),
        ("Map []", -1, True), ("Map []", 0, False), (outputs, -2, False),
    ]:
        evaluate_wire(work, wire, ledger(items, index, minting=True), expected)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="spc-typed-output-") as directory:
        work = Path(directory)
        native = ROOT / "tests/m6/native_typed_output.adb"
        run(work, "gnatmake", "-q", "-gnat2022", "-gnata", "-gnato11", "-I" + str(ROOT / "library"),
            "-I" + str(ROOT / "examples/transaction"), native)
        run(work, work / native.stem)
        check_spending(work)
        check_minting(work)
        check_stake_reference(work)
        check_input_and_output(work)
    print("Native, raw UPLC and serialized typed output checks passed.")
