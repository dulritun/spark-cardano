--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Policy_Wrappers (body)
--  Abstract: Applies checked byte parameters, decodes a policy redeemer
--    and requires the Ada policy to approve the ledger's script purpose.

with Ada.Characters.Handling;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Compiler.Data_Decoding; use Compiler.Data_Decoding;
with Compiler.Lowering;

package body Compiler.Policy_Wrappers is
   function "+" (S : String) return Unbounded_String renames To_Unbounded_String;

   ------------
   -- Render --
   ------------
   function Render
     (P : IR.Program; Target : IR.Policy_Context_Kind; Parameters : IR.Literal_Vectors.Vector;
      Form : Parameter_Form := Inline_Bytes; Allow_Unapplied : Boolean := False) return String is
      use IR;
      Policy, Term : Unbounded_String;

      --------------------
      -- Parameter_Name --
      --------------------
      function Parameter_Name (I : Positive) return String is
        ("deployment" & Ada.Strings.Fixed.Trim (I'Image, Ada.Strings.Both));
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
      if Parameters.Last_Index > P.Parameters - 1 or else
         (not Allow_Unapplied and then Parameters.Last_Index /= P.Parameters - 1)
      then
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
            if Form = Inline_Bytes then
               Append (Policy, " (con bytestring #" & Hex & ")");
            end if;
         end;
      end loop;
      if Form = Plutus_Data then
         for I in 1 .. P.Parameters - 1 loop
            Append (Policy, " " & Parameter_Name (I));
         end loop;
      end if;
      Append (Policy, " redeemer context]");
      declare
         Decision : constant String := Require (To_String (Policy), "(con unit ())");
         Redeemer : constant String :=
           (if P.Symbols (P.Parameters).Typ = Data_Type then Bind ("redeemer", "redeemerData", Decision)
            else Decode_Integer ("redeemerData", "redeemer", Decision, P.Symbols (P.Parameters).Typ));
      begin
         --  Render_Term checks the TxInfo and script purpose through
         --  its final context formal, even when the predicate is a constant.
         Term := +("(lam context " &
           Constructor ("context", "0", (+"", +"redeemerData", +""), Redeemer) & ")");
      end;
      if Form = Plutus_Data then
         --  Aiken and other CIP-57 consumers apply Data constants to the
         --  outside of the script in declared order. Validate each decoded
         --  width even if the policy never inspects that parameter.
         for I in reverse 1 .. P.Parameters - 1 loop
            declare
               Name  : constant String := Parameter_Name (I);
               Width : constant Byte_Width := Width_Of (P, I);
            begin
               Term := +Require
                 ("[(builtin lessThanEqualsInteger) [(builtin lengthOfByteString) " & Name &
                  "] (con integer 32)]", To_String (Term));
               Term := +("(lam dataParameter " &
                 Bind (Name, Checked_Bytes ("[(builtin unBData) dataParameter]", Width), To_String (Term)) & ")");
            end;
         end loop;
         for Hex of Parameters loop
            Term := +("[" & To_String (Term) & " (con data (B #" & To_String (Hex) & "))]");
         end loop;
      end if;
      return "(program 1.1.0 " & To_String (Term) & ")";
   end Render;
end Compiler.Policy_Wrappers;
