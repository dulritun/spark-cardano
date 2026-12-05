# SPDX-License-Identifier: Apache-2.0
# File: data_check.py
# Abstract: Check every V3 transaction projection, ordered Data construction,
#   traversal, lookups and asset amounts in native Ada and serialized scripts.

from pathlib import Path
import sys
import tempfile
from types import SimpleNamespace

from mint_context_check import decode, evaluate_wire
from purpose_ledger import ISSUER, ROOT, checked, ledger_cases
from evaluate import evaluate
from uplc_tools import run

EXAMPLE = ROOT / "examples/transaction"
FIELDS = ("Inputs", "Reference_Inputs", "Outputs", "Fee", "Mint", "Certificates", "Withdrawals",
          "Valid_Range", "Required_Signers", "Redeemers", "Datums", "Transaction_Id", "Votes",
          "Proposals", "Treasury_Amount", "Treasury_Donation")


def integer(n):
    return {"int": n}


def octets(value):
    return {"bytes": value}


def constructor(tag, *fields):
    return {"constructor": tag, "fields": list(fields)}


def mapping(*pairs):
    return {"map": [{"k": k, "v": v} for k, v in pairs]}


def render(data, native=False):
    def child(d):
        return render(d, native)

    if "int" in data:
        n = data["int"]
        return f'D.Integer_Data (Big.From_String ("{n}"))' if native else f"I {n}"
    if "bytes" in data:
        value = data["bytes"]
        if not native:
            return "B #" + value
        values = bytes.fromhex(value)
        elements = ", ".join(f"{i} => {b}" for i, b in enumerate(values, 1))
        return "D.Bytes_Data (C.Bytes'(" + (elements or "1 .. 0 => 0") + "))"
    if "map" in data:
        pairs = [(child(e["k"]), child(e["v"])) for e in data["map"]]
        if native:
            result = "D.Empty_Map"
            for k, v in reversed(pairs):
                result = f"D.Prepend_Entry ({k}, {v}, {result})"
            return result
        return "Map [" + ", ".join(f"({k}, {v})" for k, v in pairs) + "]"
    entries = [child(item) for item in data.get("fields", data.get("list", []))]
    if not native:
        tag = "Constr " + str(data["constructor"]) if "constructor" in data else "List"
        return tag + " [" + ", ".join(entries) + "]"
    result = "D.Empty_List"
    for entry in reversed(entries):
        result = f"D.Prepend ({entry}, {result})"
    if "constructor" in data:
        return f'D.Make_Constructor ({data["constructor"]}, {result})'
    return result


def asset_cases():
    policy, name = octets("aa"), octets("01")
    names = {"list": [policy, name]}
    other = (octets("cc"), mapping((octets("10"), integer(2))))
    for label, amount in (("positive", 3), ("burn", -3), ("large", 2**95)):
        tokens = mapping(other, (policy, mapping((octets("00"), integer(2)), (name, integer(amount)))))
        datum = constructor(4, tokens, names)
        yield label, True, datum, integer(amount)
        yield label + " mismatch", False, datum, integer(amount + 1)
    tokens = mapping((policy, mapping((name, integer(8)), (name, integer(10)))))
    yield "first duplicate", True, constructor(4, tokens, names), integer(8)
    yield "last duplicate", False, constructor(4, tokens, names), integer(10)
    yield "absent policy", False, constructor(4, mapping(other), names), integer(0)
    yield "absent name", False, constructor(4, mapping((policy, mapping())), names), integer(0)
    yield "wrong element kind", False, constructor(4, tokens, mapping()), integer(8)
    yield "short list", False, constructor(4, tokens, {"list": [policy]}), integer(8)
    yield "wrong constructor", False, constructor(0, tokens, names), integer(8)


def asset_ledger_cases(envelope, work):
    for label, expected, datum, redeemer in asset_cases():
        result = evaluate(SimpleNamespace(envelope=envelope, purpose="spend", datum=datum, redeemer=redeemer,
                                         steps=None, memory=None), work)
        yield {"case": label, "expected": "accepted" if expected else "rejected",
               "transaction": {"datum": datum, "redeemer": redeemer},
               "actual": {k: v for k, v in result.items() if k in ("result", "reason", "steps", "memory")}}


def check(work):
    args = [ROOT / "scripts/spc", "build", EXAMPLE / "transaction.gpr", "--entry"]
    envelope = work / "inspect.plutus"
    checked(*args, "Inspect_Transaction", "--target", "plutus-v3-multi", "--param-bytes", ISSUER, "-o", envelope)
    for row in ledger_cases(envelope, "multi", work):
        if row["actual"]["result"] != row["expected"]:
            raise ValueError(row)

    # Distinct sentinels distinguish adjacent fields of the same Data kind.
    source = work / "check_fields.adb"
    expr = [f"Cardano.Data.As_Integer (Cardano.Transactions.{name} (Ctx)) = {i + 100}"
            for i, name in enumerate(FIELDS)]
    source.write_text("with Ada.Numerics.Big_Numbers.Big_Integers; use Ada.Numerics.Big_Numbers.Big_Integers;\n"
                      "with Cardano.Data; use type Cardano.Data.Value; with Cardano.Transactions;\n"
                      "function Check_Fields (R : Cardano.Data.Value; Ctx : Cardano.Transactions.Transaction_Context)"
                      " return Boolean is begin return " + "\n and then ".join(expr) +
                      "\n and then R = Cardano.Transactions.Redeemer (Ctx) and then Cardano.Data.As_Integer (R) = 200"
                      "\n and then Cardano.Data.Tag (Cardano.Transactions.Script_Info (Ctx)) = 0; end Check_Fields;")
    script = decode(work, checked(ROOT / "scripts/spc", source, "--target", "plutus-v3-multi"))
    fields = [integer(100 + i) for i in range(len(FIELDS))]
    purpose = constructor(0, octets(ISSUER))
    context = constructor(0, constructor(0, *fields), integer(200), purpose)
    cases = [("canonical positions", True, context)]
    for i, field in enumerate(FIELDS):
        altered = list(fields)
        altered[i] = integer(0)
        cases.append((field, False, constructor(0, constructor(0, *altered), integer(200), purpose)))
    cases.extend([("redeemer", False, constructor(0, constructor(0, *fields), integer(201), purpose)),
                  ("bad purpose", False, constructor(0, constructor(0, *fields), integer(200), constructor(6))),
                  ("short policy id", False, constructor(0, constructor(0, *fields), integer(200), constructor(0, octets("ab")))),
                  ("short TxInfo", False, constructor(0, constructor(0, *fields[:-1]), integer(200), purpose))])

    native_checks = []
    for label, expected, datum in cases:
        evaluate_wire(work, script, render(datum), expected)
        native_checks.append(f'pragma Assert (Fields_OK ({render(datum, True)}) = {expected}, "{label}");')

    checked(*args, "Inspect_Assets", "--target", "plutus-v3-spending", "-o", envelope)
    for row in asset_ledger_cases(envelope, work):
        if row["actual"]["result"] != row["expected"] or row["actual"].get("reason", "evaluation") != "evaluation":
            raise ValueError(row)
        datum, redeemer = (row["transaction"][key] for key in ("datum", "redeemer"))
        expected = row["expected"] == "accepted"
        native_checks.append(f'pragma Assert (Assets_OK ({render(datum, True)}, {render(redeemer, True)}) = {expected}, "{row["case"]}");')

    driver = work / "native_data.adb"
    driver.write_text('''with Ada.Numerics.Big_Numbers.Big_Integers; with Cardano.Data;
with Cardano.Contexts; with Cardano.Transactions; with Check_Fields; with Inspect_Assets;
procedure Native_Data is
   package D renames Cardano.Data;
   package C renames Cardano.Contexts;
   package Big renames Ada.Numerics.Big_Numbers.Big_Integers;
   function Fields_OK (Raw : D.Value) return Boolean is
   begin
      declare
         Ctx : constant Cardano.Transactions.Transaction_Context := Cardano.Transactions.From_Data (Raw);
      begin return Check_Fields (Cardano.Transactions.Redeemer (Ctx), Ctx); end;
   exception when Constraint_Error => return False; end;
   function Assets_OK (Datum, Redeemer : D.Value) return Boolean is
   begin return Inspect_Assets (Datum, Redeemer);
   exception when Constraint_Error => return False; end;
begin
''' + "\n".join(native_checks) + "\nend Native_Data;\n")
    run(work, "gnatmake", "-q", "-gnat2022", "-gnata", "-gnato11", "-I" + str(ROOT / "library"), "-I" + str(EXAMPLE), driver)
    run(work, work / "native_data")
    print(f"18 real six-purpose transactions, {len(cases)} projection/boundary and {len(list(asset_cases()))} asset cases passed.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="spc-raw-tx-") as directory:
        check(Path(directory))
