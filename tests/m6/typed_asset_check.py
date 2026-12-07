# SPDX-License-Identifier: Apache-2.0
# File: typed_asset_check.py
# Abstract: Exercise exact native asset lookup on selected transaction outputs
#   and resolved inputs in native Ada, raw UPLC and serialized Conway scripts.

import json
from pathlib import Path
import tempfile

from mint_context_check import ROOT, apply_constants, asset, constr, decode, evaluate_wire, mapping, run
from typed_output_check import BUYER, NOTHING, OWN, SCRIPT, SELLER, Spend, context_fields, wire_list

POLICY = "aa" * 28
OTHER = "bb" * 28
TICKET = b"TICKET".hex()
DATUM = constr(0, BUYER, "B #" + POLICY, "B #" + TICKET)


def output(assets=(), amount=5_000_000, key=BUYER, kind=0):
    addr = constr(0, constr(kind, key), NOTHING)
    return constr(0, addr, mapping([("", asset("", amount)), *assets]), constr(0), NOTHING)


def context(outputs, redeemer, datum=DATUM, resolved=None, minting=False):
    fields, _, _ = context_fields(Spend())
    fields[2] = wire_list(*outputs)
    if resolved is not None:
        fields[0] = wire_list(constr(0, OWN, resolved))
    purpose = constr(0, SCRIPT) if minting else constr(1, OWN, constr(0, datum))
    return constr(0, constr(0, *fields), redeemer, purpose)


def example_cases():
    one = (POLICY, asset(TICKET, 1))
    exact = output([one])
    yield "ticket on selected sibling", [output(), exact], True
    yield "quantity absent with rich sibling", [exact, output()], False
    yield "lookalike policy", [exact, output([(OTHER, asset(TICKET, 1))])], False
    yield "different raw name", [exact, output([(POLICY, asset(b"ticket".hex(), 1))])], False
    yield "two units", [exact, output([(POLICY, asset(TICKET, 2))])], False
    yield "zero units", [exact, output([(POLICY, asset(TICKET, 0))])], False
    yield "wrong payee", [exact, output([one], key=SELLER)], False
    yield "script payment credential", [exact, output([one], kind=1)], False
    yield "one lovelace short", [exact, output([one], amount=4_999_999)], False
    yield "unrelated policy", [exact, output([(OTHER, asset(TICKET, 8)), one])], True
    yield "unrelated quantity remains opaque", [
        exact, output([(POLICY, mapping([("00", "B #ff"), (TICKET, "I 1")]))])], True
    for label, entries in [
        ("duplicate selected policy", [one, (POLICY, asset("01", 1))]),
        ("duplicate selected policy before match", [(POLICY, asset("01", 1)), one]),
        ("duplicate selected name", [(POLICY, mapping([(TICKET, "I 1"), (TICKET, "I 1")]))]),
        ("negative selected quantity", [(POLICY, asset(TICKET, -1))]),
        ("selected quantity has the wrong kind", [(POLICY, mapping([(TICKET, "B #")]))]),
        ("malformed selected policy map", [(POLICY, "List []")]),
        ("oversized sibling name", [(POLICY, mapping([(TICKET, "I 1"), ("00" * 33, "I 0")]))]),
        ("non-byte sibling name", [(POLICY, f"Map [(I 1, I 2), (B #{TICKET}, I 1)]")]),
    ]:
        yield label, [exact, output(entries)], None


def check_example(work):
    build = [ROOT / "scripts/spc", "build", ROOT / "examples/transaction/transaction.gpr", "--entry", "Ticket_Payout"]
    raw = work / "ticket.uplc"
    run(work, *build, "-o", raw)
    envelope = run(work, *build, "--target", "plutus-v3-spending").stdout
    blueprint = json.loads(run(work, *build, "--target", "cip57").stdout)
    validator, = blueprint["validators"]
    assert validator["compiledCode"] == json.loads(envelope)["cborHex"] and "parameters" not in validator
    datum_key = validator["datum"]["schema"]["$ref"].removeprefix("#/definitions/").replace("~1", "/")
    datum, = blueprint["definitions"][datum_key]["anyOf"]
    assert datum["dataType"] == "constructor" and datum["index"] == 0
    assert [field["title"] for field in datum["fields"]] == ["payee", "policy", "name"]
    for field, width in zip(datum["fields"], (28, 28, 6)):
        schema = blueprint["definitions"][field["$ref"].removeprefix("#/definitions/")]
        assert schema == {"dataType": "bytes", "minLength": width, "maxLength": width}
    wire = decode(work, envelope)
    for label, outputs, expected in example_cases():
        ledger = context(outputs, "I 1")
        result = apply_constants(work, raw, f"data ({DATUM})", "integer 1", f"data ({ledger})")
        if expected is None:
            ok = result.returncode == 1 and "machine terminated because of an error" in result.stderr
        else:
            ok = result.returncode == 0 and result.stdout.strip() == f"(con bool {expected})"
        if not ok:
            raise RuntimeError(f"{label}: expected {expected}, got {result.stdout} {result.stderr}")
        evaluate_wire(work, wire, ledger, expected is True)


def check_spending_input(work):
    # Both byte strings are unconstrained at the entry. Applying the typed
    # function must enforce the policy width and name bound at the call.
    source = work / "input_asset.adb"
    source.write_text("""with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;
with Cardano.Contexts; with Cardano.Transactions;
function Input_Asset
  (Policy, Name : Cardano.Contexts.Bytes; Ctx : Cardano.Contexts.Spending_Context) return Boolean is
   Item : constant Cardano.Transactions.Transaction_Input :=
     Cardano.Transactions.Input_At (Ctx, Cardano.Transactions.Own_Reference (Ctx));
begin
   return Cardano.Transactions.Asset_Quantity (Item.Resolved, Policy, Name) = Item.Resolved.Lovelace;
end Input_Asset;
""")
    wire = decode(work, run(work, ROOT / "scripts/spc", source, "--target", "plutus-v3-spending").stdout)
    for key, name, entries, expected_qty, expected in [
        (POLICY, "", [(POLICY, asset("", 12))], 12, True),
        (POLICY, "00ff", [(POLICY, asset("00ff", 2**100))], 2**100, True),
        (POLICY, "80" * 32, [(POLICY, asset("80" * 32, 91))], 91, True),
        (POLICY, TICKET, [(OTHER, asset(TICKET, 5))], 0, True),
        (POLICY, TICKET, [(POLICY, asset("00", 5))], 0, True),
        (POLICY, TICKET, [(POLICY, asset(TICKET, 5))], 6, False),
        ("", "", [], 0, False), ("aa" * 27, "", [], 0, False), ("aa" * 29, "", [], 0, False),
        (POLICY, "ab" * 33, [], 0, False),
    ]:
        # A new output always carries a decoy. Only the spent output is queried.
        decoy = output([(POLICY, asset(TICKET, 99))])
        tx = context([decoy], "B #" + name, datum="B #" + key, resolved=output(entries, expected_qty))
        evaluate_wire(work, wire, tx, expected)


def check_minting_output(work):
    source = work / "mint_asset.adb"
    source.write_text("""with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;
with Cardano.Contexts; with Cardano.Data; with Cardano.Transactions;
function Mint_Asset (Action : Cardano.Data.Value; Ctx : Cardano.Contexts.Minting_Context) return Boolean is
   Payout : constant Cardano.Transactions.Transaction_Output := Cardano.Transactions.Output_At (Ctx, 0);
begin
   return Payout.Lovelace = 0 or else
     Cardano.Transactions.Asset_Quantity (Payout, Payout.Address.Payment_Hash, Cardano.Data.As_Bytes (Action)) = Payout.Lovelace;
end Mint_Asset;
""")
    wire = decode(work, run(work, ROOT / "scripts/spc", source, "--target", "plutus-v3-minting").stdout)
    for name, amount, expected in [("00ff", 13, True), ("ff00", 13, False), ("00" * 33, 13, False),
                                   ("00" * 33, 0, True)]:
        payout = output([(POLICY, asset("00ff", 13))], amount, key="B #" + POLICY)
        evaluate_wire(work, wire, context([payout], "B #" + name, minting=True), expected)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="spc-typed-assets-") as directory:
        work = Path(directory)
        native = ROOT / "tests/m6/native_typed_asset.adb"
        run(work, "gnatmake", "-q", "-gnat2022", "-gnata", "-gnato11", "-I" + str(ROOT / "library"),
            "-I" + str(ROOT / "examples/transaction"), native)
        run(work, work / native.stem)
        check_example(work)
        check_spending_input(work)
        check_minting_output(work)
    print("Native, raw UPLC and serialized typed native-asset checks passed.")
