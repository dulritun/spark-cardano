# SPDX-License-Identifier: Apache-2.0
# File: typed_input_check.py
# Abstract: Verify the native transaction views and serialized lookup of a
#   designated ordinary input, including minting and spending entry points.

import json
from pathlib import Path
import tempfile

from mint_context_check import ROOT, constr, context, decode, evaluate_wire, run


def check(work):
    project = ROOT / "examples/transaction/transaction.gpr"
    native = ROOT / "tests/m6/native_typed_input.adb"
    run(work, "gnatmake", "-q", "-gnat2022", "-gnata", "-gnato11", "-I" + str(ROOT / "library"),
        "-I" + str(project.parent), native)
    run(work, work / native.stem)

    build = [ROOT / "scripts/spc", "build", project, "--entry", "Minimum_Input"]
    envelope = run(work, *build, "--target", "plutus-v3-spending").stdout
    blueprint = json.loads(run(work, *build, "--target", "cip57").stdout)
    validator, = blueprint["validators"]
    assert validator["compiledCode"] == json.loads(envelope)["cborHex"] and "parameters" not in validator

    # A second author selects an arbitrary key input in a minting context and
    # compares its credential and arbitrary-precision amount with expectations.
    probe = work / "verify_input.adb"
    probe.write_text("""with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;
with Cardano.Contexts; use type Cardano.Contexts.Bytes;
with Cardano.Transactions;
function Verify_Input
  (Seed : Cardano.Transactions.Output_Reference; Owner : Cardano.Contexts.Key_Hash;
   Amount : Big_Integer; Ctx : Cardano.Contexts.Minting_Context) return Boolean is
   Item : constant Cardano.Transactions.Transaction_Input := Cardano.Transactions.Input_At (Ctx, Seed);
   Resolved : constant Cardano.Transactions.Transaction_Output := Item.Resolved;
   Addr : constant Cardano.Transactions.Payment_Address := Resolved.Address;
begin
   return Item.Reference.Index = Seed.Index and then not Addr.Is_Script
     and then Addr.Payment_Hash = Owner and then Resolved.Lovelace = Amount;
end Verify_Input;
""")
    txid, owner = "01" * 32, "02" * 28
    envelope = run(work, ROOT / "scripts/spc", probe, "--target", "plutus-v3-minting",
                   "--param-output-reference", txid + "#1", "--param-data-bytes", owner).stdout
    wire = decode(work, envelope)
    nothing = constr(1)

    def ordinary(index, kind, payment, ada):
        ref = constr(0, "B #" + txid, f"I {index}")
        addr = constr(0, constr(kind, "B #" + payment), nothing)
        value = f"Map [(B #, Map [(B #, I {ada})])]"
        return constr(0, ref, constr(0, addr, value, constr(0), nothing))

    huge = 2**80
    sibling = ordinary(0, 0, owner, huge)
    for kind, payment, lovelace, action, expected in [
        (0, owner, huge, huge, True), (0, owner, 0, 0, True),
        (0, owner, huge - 1, huge, False), (1, owner, huge, huge, False),
        (0, "03" * 28, huge, huge, False),
    ]:
        selected = ordinary(1, kind, payment, lovelace)
        data = context("Map []", redeemer=f"I {action}", inputs=f"List [{sibling}, {selected}]")
        evaluate_wire(work, wire, data, expected)
    selected = ordinary(1, 0, owner, huge)
    data = context("Map []", redeemer=f"I {huge}", inputs=f"List [{sibling}]", reference_inputs=f"List [{selected}]")
    evaluate_wire(work, wire, data, False)


def rejected_signatures(work):
    declarations = "with Cardano.Contexts; with Cardano.Transactions;\n"
    spending = "(D, R : Integer; C : Cardano.Contexts.Spending_Context)"
    own_input = "Cardano.Transactions.Input_At (C, Cardano.Transactions.Own_Reference (C))"
    cases = [
        ("view_formal", "(X : Cardano.Transactions.Transaction_Input) return Boolean",
         "begin return X.Resolved.Address.Is_Script;", "transaction views require a typed local constant"),
        ("view_result", spending + " return Cardano.Transactions.Transaction_Output",
         f"begin return {own_input}.Resolved;", "transaction views require a typed local constant"),
        ("view_equality", spending + " return Boolean",
         f"X : constant Cardano.Transactions.Payment_Address := {own_input}.Resolved.Address; "
         "begin return X = X;", "select fields to compare transaction views"),
    ]
    for name, signature, body, diagnostic in cases:
        source = work / (name + ".adb")
        source.write_text(declarations + "use type Cardano.Transactions.Payment_Address;\n"
                          + f"function {name} {signature} is {body} end {name};\n")
        result = run(work, ROOT / "scripts/spc", source, check=False)
        assert result.returncode and diagnostic in result.stderr, result


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="spc-typed-input-") as folder:
        check(Path(folder))
        rejected_signatures(Path(folder))
    print("Native and serialized typed input lookup checks passed.")
