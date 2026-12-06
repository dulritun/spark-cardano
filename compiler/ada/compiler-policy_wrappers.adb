--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Policy_Wrappers (body)
--  Abstract: Applies checked byte parameters, decodes a policy redeemer
--    and requires the Ada policy to approve the ledger's supplied script purpose.

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Characters.Handling;
with Compiler.Data_Decoding; use Compiler.Data_Decoding;
with Compiler.Lowering;

package body Compiler.Policy_Wrappers is
   function "+" (S : String) return Unbounded_String renames To_Unbounded_String;

   ------------
   -- Render --
   ------------
   function Render (P : IR.Program; Target : IR.Policy_Context_Kind; Parameters : IR.Literal_Vectors.Vector) return String is
      use IR;
      Policy : Unbounded_String;
   begin
      if (P.Context /= Target and then not (P.Context = Raw_Transaction and Target = Multi)) or else P.Datum_Fields /= 0
        or else P.Result_Type /= Bool_Type or else P.Parameters = 0
        or else P.Symbols (P.Parameters).Typ not in Int_Type | Ledger_Type | Enum_Type | Data_Type
        or else (for some I in 1 .. P.Parameters - 1 => P.Symbols (I).Typ /= Bytes_Type)
      then
         raise Constraint_Error with Ada.Characters.Handling.To_Lower (Target'Image) &
           " entry requires leading byte parameters, an integer, enum or raw Data redeemer, a final " &
           Context_Type_Name (Target) & ", and a Boolean result";
      end if;
      if Parameters.Last_Index /= P.Parameters - 1 then
         raise Constraint_Error with "supply one --param-bytes argument per deployment parameter";
      end if;
      Policy := +"[";
      Append (Policy, Lowering.Render_Term (P));
      for I in 1 .. Parameters.Last_Index loop
         declare
            Hex : constant String := To_String (Parameters (I));
            Width : constant Byte_Width := Width_Of (P, I);
         begin
            if Hex'Length > 64 or else Hex'Length mod 2 /= 0 or else
              (for some C of Hex => C not in '0' .. '9' | 'A' .. 'F' | 'a' .. 'f')
            then
               raise Constraint_Error with "--param-bytes requires 0 to 32 hexadecimal bytes";
            elsif Width >= 0 and then Width /= Hex'Length / 2 then
               raise Constraint_Error with "--param-bytes length differs from the Ada formal";
            end if;
            Append (Policy, " (con bytestring #" & Hex & ")");
         end;
      end loop;
      Append (Policy, " redeemer context]");
      declare
         Decision : constant String := Require (To_String (Policy), "(con unit ())");
         Redeemer : constant String :=
           (if P.Symbols (P.Parameters).Typ = Data_Type then Bind ("redeemer", "redeemerData", Decision)
            else Decode_Integer ("redeemerData", "redeemer", Decision, P.Symbols (P.Parameters).Typ));
      begin
         --  Render_Term checks the TxInfo and script purpose through
         --  its final context formal, even when the predicate is a constant.
         return "(program 1.1.0 (lam context " &
           Constructor ("context", "0", (+"", +"redeemerData", +""), Redeemer) & "))";
      end;
   end Render;
end Compiler.Policy_Wrappers;
