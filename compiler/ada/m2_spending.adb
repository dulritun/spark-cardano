--  SPDX-License-Identifier: Apache-2.0
--  Unit: M2_Spending (body)
--  Abstract: Emits a UPLC spending validator that decodes the datum and
--    redeemer before applying the predicate.

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Compiler.Lowering;

package body M2_Spending is
   ----------
   -- Bind --
   ----------
   function Bind (Name, Value, Continuation : String) return String is
     ("[(lam " & Name & " " & Continuation & ") " & Value & "]");

   --  UPLC application is strict. Delay both outcomes so a successful
   --  check never evaluates its error alternative.
   -------------
   -- Require --
   -------------
   function Require (Test, Continuation : String) return String is
     ("(force [(force (builtin ifThenElse)) " & Test &
      " (delay " & Continuation & ") (delay (error))])");

   type Field_Names is array (Positive range <>) of Unbounded_String;
   function "+" (Name : String) return Unbounded_String renames To_Unbounded_String;

   -----------------
   -- Constructor --
   -----------------
   function Constructor
     (Value, Tag : String; Fields : Field_Names; Continuation : String) return String
   is
      --  Consume exactly one list cell for each field, binding the values the
      --  predicate uses. tailList fails on missing fields. nullList rejects
      --  trailing fields. Each new xs shadows the preceding list tail.
      Term : Unbounded_String :=
        +Require ("[(force (builtin nullList)) xs]", Continuation);
   begin
      for Name of reverse Fields loop
         Term := +Bind ("xs", "[(force (builtin tailList)) xs]", To_String (Term));
         if Length (Name) > 0 then
            Term := +Bind (To_String (Name), "[(force (builtin headList)) xs]",
                           To_String (Term));
         end if;
      end loop;
      return Bind
        ("pair", "[(builtin unConstrData) " & Value & "]",
         Require ("[(builtin equalsInteger) [(force (force (builtin fstPair))) pair]" &
                  " (con integer " & Tag & ")]",
                  Bind ("xs", "[(force (force (builtin sndPair))) pair]", To_String (Term))));
   end Constructor;

   --------------------
   -- Decode_Integer --
   --------------------
   function Decode_Integer
     (Data, Name, Continuation : String; Typ : Compiler.IR.Scalar_Type) return String
   is
      use type Compiler.IR.Scalar_Type;
   begin
      if Typ = Compiler.IR.Ledger_Type then
         return Bind (Name, "[(builtin unIData) " & Data & "]", Continuation);
      end if;
      return Bind
        (Name, "[(builtin unIData) " & Data & "]",
         Require ("[(builtin lessThanEqualsInteger) (con integer -2147483648) " & Name & "]",
                  Require ("[(builtin lessThanEqualsInteger) " & Name &
                           " (con integer 2147483647)]", Continuation)));
   end Decode_Integer;

   ------------
   -- Render --
   ------------
   function Render (P : Compiler.IR.Program) return String is
      use type Compiler.IR.Scalar_Type;
   begin
      if P.Parameters /= 2 or else P.Result_Type /= Compiler.IR.Bool_Type
        or else P.Symbols (1).Typ not in Compiler.IR.Int_Type | Compiler.IR.Ledger_Type
        or else P.Symbols (2).Typ not in Compiler.IR.Int_Type | Compiler.IR.Ledger_Type
      then
         raise Constraint_Error with
           "Plutus V3 spending entry must take two integer parameters (Integer or Big_Integer) and return Boolean";
      end if;
      declare
         Decision : constant String :=
           Require ("[" & Compiler.Lowering.Render_Term (P) & " datum redeemer]", "(con unit ())");
         Scalars : constant String := Decode_Integer
           ("datumData", "datum",
            Decode_Integer ("redeemerData", "redeemer", Decision, P.Symbols (2).Typ),
            P.Symbols (1).Typ);
         --  Just datum, SpendingScript outRef maybeDatum, and
         --  ScriptContext txInfo redeemer scriptInfo, respectively. The
         --  ledger supplies txInfo and outRef; this scalar entry uses neither.
         Present_Datum : constant String :=
           Constructor ("maybeDatum", "0", (1 => +"datumData"), Scalars);
         Spending : constant String :=
           Constructor ("scriptInfo", "1", (+"", +"maybeDatum"), Present_Datum);
         Context : constant String :=
           Constructor ("context", "0", (+"", +"redeemerData", +"scriptInfo"), Spending);
      begin
         return "(program 1.1.0 (lam context " & Context & "))";
      end;
   end Render;
end M2_Spending;
