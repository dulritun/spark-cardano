--  SPDX-License-Identifier: Apache-2.0
--  Unit: M2_Spending (body)
--  Abstract: Emits a UPLC spending validator that decodes the datum and
--    redeemer before applying the predicate.

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Compiler.Data_Decoding; use Compiler.Data_Decoding;
with Compiler.Lowering;

package body M2_Spending is
   function "+" (Name : String) return Unbounded_String renames To_Unbounded_String;

   ------------
   -- Render --
   ------------
   function Render (P : Compiler.IR.Program) return String is
      use type Compiler.IR.Scalar_Type;
      use type Compiler.IR.Context_Kind;
   begin
      if P.Context in Compiler.IR.Minting .. Compiler.IR.Raw_Transaction or else P.Result_Type /= Compiler.IR.Bool_Type
        or else (if P.Datum_Fields = 0 then P.Parameters /= 2
                 else P.Parameters - P.Datum_Fields /= 1)
        or else (P.Datum_Fields = 0 and then
                   P.Symbols (1).Typ not in Compiler.IR.Int_Type | Compiler.IR.Ledger_Type | Compiler.IR.Bytes_Type | Compiler.IR.Data_Type)
        or else P.Symbols (P.Parameters).Typ not in
          Compiler.IR.Int_Type | Compiler.IR.Ledger_Type | Compiler.IR.Enum_Type | Compiler.IR.Bytes_Type | Compiler.IR.Data_Type
      then
         raise Constraint_Error with
           "Plutus V3 spending entry must take an integer, byte-string, raw Data or record datum and an integer, " &
           "byte-string, raw Data or enumeration redeemer, and return Boolean";
      end if;
      declare
         --  The predicate's record formal decodes its own constructor. A
         --  scalar datum needs decoding from Data before predicate application.
         Datum_Arg : constant String := (if P.Datum_Fields = 0 then "datum" else "datumData");
         Context_Arg : constant String := (if P.Context = Compiler.IR.Spending then " context" else "");
         Decision : constant String := Require
           ("[" & Compiler.Lowering.Render_Term (P) & " " & Datum_Arg & " redeemer" &
            Context_Arg & "]", "(con unit ())");
         Redeemer : constant String :=
           (if P.Symbols (P.Parameters).Typ = Compiler.IR.Bytes_Type then
               Bind ("redeemer", "[(builtin unBData) redeemerData]", Decision)
            elsif P.Symbols (P.Parameters).Typ = Compiler.IR.Data_Type then Bind ("redeemer", "redeemerData", Decision)
            else Decode_Integer ("redeemerData", "redeemer", Decision, P.Symbols (P.Parameters).Typ));
         Arguments : constant String :=
           (if P.Datum_Fields > 0 then Redeemer
            elsif P.Symbols (1).Typ = Compiler.IR.Bytes_Type then
                Bind ("datum", "[(builtin unBData) datumData]", Redeemer)
            elsif P.Symbols (1).Typ = Compiler.IR.Data_Type then Bind ("datum", "datumData", Redeemer)
            else Decode_Integer ("datumData", "datum", Redeemer, P.Symbols (1).Typ));
         --  Just datum, SpendingScript outRef maybeDatum, and
         --  ScriptContext txInfo redeemer scriptInfo, respectively. A
         --  context-aware predicate receives this same ledger-supplied
         --  context as its third argument.
         Present_Datum : constant String :=
           Constructor ("maybeDatum", "0", (1 => +"datumData"), Arguments);
         Spending : constant String :=
           Constructor ("scriptInfo", "1", (+"", +"maybeDatum"), Present_Datum);
         Context : constant String :=
           Constructor ("context", "0", (+"", +"redeemerData", +"scriptInfo"), Spending);
      begin
         return "(program 1.1.0 (lam context " & Context & "))";
      end;
   end Render;
end M2_Spending;
