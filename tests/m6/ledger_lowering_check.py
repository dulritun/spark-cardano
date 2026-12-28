# SPDX-License-Identifier: Apache-2.0
# File: ledger_lowering_check.py
# Abstract: Exercise raw V3 context decoding, strict projections and ordered
#   Data searches using the native library and serialized programs.

from pathlib import Path
from tempfile import TemporaryDirectory

from mint_context_check import ROOT, constr, context, decode, evaluate_wire, run


def build_sources(work):
    (work / "search.gpr").write_text(f"""project Search is
   for Source_Dirs use (".", "{ROOT / 'library'}");
end Search;
""")
    (work / "rules.ads").write_text("""with Cardano.Data;
package Rules with SPARK_Mode is
   use type Cardano.Data.Value;
   function Matches (Item, Key : Cardano.Data.Value) return Boolean is
     (Cardano.Data.Field (Item, 0) = Key);
end Rules;
""")
    (work / "inspect.adb").write_text("""with Cardano.Data;
with Cardano.Transactions;
with Rules;
use type Cardano.Data.Value;

-------------
-- Inspect --
-------------
function Inspect (Action : Cardano.Data.Value; Ctx : Cardano.Transactions.Transaction_Context)
  return Boolean with SPARK_Mode
is
   Key : constant Cardano.Data.Value := Cardano.Data.Element (Action, 2);
   Entries : constant Cardano.Data.Value := Cardano.Transactions.Mint (Ctx);
begin
   return Action = Cardano.Transactions.Redeemer (Ctx)
     and then Cardano.Data.Map_Key (Entries, 1) = Key
     and then Cardano.Data.Map_Value (Entries, 1) = Cardano.Data.Find
       (Cardano.Transactions.Inputs (Ctx), Key, Rules.Matches'Access)
     and then Cardano.Data.Exactly_One
       (Cardano.Transactions.Reference_Inputs (Ctx), Key, Rules.Matches'Access);
end Inspect;
""")
    (work / "native_search.adb").write_text("""with Cardano.Data; use Cardano.Data;
with Rules;

-------------------
-- Native_Search --
-------------------
procedure Native_Search is
   Key : constant Value := Integer_Data (3);
   Hit : constant Value := Make_Constructor (0, Prepend (Key, Empty_List));
   Miss : constant Value := Make_Constructor (0, Prepend (Integer_Data (4), Empty_List));
   Items : constant Value := List_Data ((Miss, Hit, Empty_List));
   Unused : Value;
begin
   pragma Assert (Find (Items, Key, Rules.Matches'Access) = Hit);
   pragma Assert (not Exactly_One (Empty_List, Key, Rules.Matches'Access));
   pragma Assert (Exactly_One (List_Data ((Hit, Miss)), Key, Rules.Matches'Access));
   pragma Assert (not Exactly_One (Prepend (Hit, Items), Key, Rules.Matches'Access));
   begin
      Unused := Find (Empty_List, Key, Rules.Matches'Access);
      raise Program_Error;
   exception
      when Constraint_Error => null;
   end;
   begin
      Unused := Field (Items, 0);
      raise Program_Error;
   exception
      when Constraint_Error => null;
   end;
end Native_Search;
""")


def cases(spending_only):
    # Synthetic fields keep the result of each projection distinguishable.
    hit = constr(0, "I 3")
    miss = constr(0, "I 4")
    entries = f"Map [(I 2, {miss}), (I 3, {hit})]"
    ref = constr(0, "B #" + "11" * 32, "I 0")
    spend = constr(1, ref, constr(1))

    def wire(items=hit, refs=hit, action="List [I 1, I 2, I 3]", mint=entries, purpose=spend, count=16):
        return context(mint, redeemer=action, purpose=purpose, field_count=count,
                       inputs=f"List [{items}]", reference_inputs=f"List [{refs}]")

    yield wire(), True
    yield wire(items=f"{miss}, {hit}, I 0", refs=f"{miss}, {hit}"), True
    yield wire(action=constr(0, "I 1", "I 2", "I 3")), True
    yield wire(purpose=constr(0, "B #" + "22" * 28)), not spending_only
    yield wire(items=f"I 0, {hit}"), False
    yield wire(items="List [I 3]"), False
    yield wire(items=miss), False
    yield wire(items=""), False
    yield wire(items=f"{constr(0, 'I 3', 'I 7')}, {hit}"), False
    yield wire(refs=""), False
    yield wire(refs=f"{hit}, {hit}"), False
    yield wire(refs=f"{hit}, I 0"), False
    yield wire(action="List [I 1, I 2]"), False
    yield wire(mint=f"Map [(I 3, {hit})]"), False
    yield wire(mint=f"Map [(I 2, {miss}), (I 4, {hit})]"), False
    yield wire(mint="List []"), False
    yield wire(purpose=constr(1, ref)), False
    yield wire(count=15), False
    yield wire(count=17), False
    yield wire().replace("Constr 0", "Constr 1", 1), False
    yield wire()[:-1] + ", I 0]", False


with TemporaryDirectory(prefix="spc-ledger-lowering-") as tmp:
    work = Path(tmp)
    build_sources(work)
    run(work, "gnatmake", "-q", "-gnat2022", "-gnata", "-gnato11", "-I" + str(ROOT / "library"),
        "native_search.adb")
    run(work, work / "native_search")
    for target, protocol in (("multi", "10"), ("multi", "11"), ("spending", "11")):
        result = run(work, ROOT / "scripts/spc", "build", work / "search.gpr", "--entry", "Inspect",
                     "--target", "plutus-v3-" + target, "--protocol-major", protocol)
        script = decode(work, result.stdout)
        for index, (data, expected) in enumerate(cases(target == "spending"), 1):
            evaluate_wire(work, script, data, expected)
        print(f"{target} protocol {protocol} passed {index} context and search cases")
