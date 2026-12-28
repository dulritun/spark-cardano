--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Policy_Wrappers (body)
--  Abstract: Applies typed deployment parameters, decodes a policy redeemer
--    and requires the Ada policy to approve the ledger's script purpose.

with Ada.Characters.Handling;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Compiler.Data_Decoding; use Compiler.Data_Decoding;
with Compiler.Lowering;

package body Compiler.Policy_Wrappers is
   function "+" (S : String) return Unbounded_String renames To_Unbounded_String;

   -----------------
   -- Hexadecimal --
   -----------------
   function Hexadecimal (Text : String) return Boolean is
     (for all C of Text => C in '0' .. '9' | 'A' .. 'F' | 'a' .. 'f');

   ---------------------
   -- Reference_Value --
   ---------------------
   function Reference_Value (Text : String) return String is
      Separator : constant Natural := Ada.Strings.Fixed.Index (Text, "#");
      Index : Natural := 0;
   begin
      if Separator = 0 or else Separator - Text'First /= 64 or else
        not Hexadecimal (Text (Text'First .. Separator - 1))
      then
         raise Constraint_Error with "--param-output-reference requires a 32-byte transaction ID followed by #INDEX";
      end if;
      if Separator = Text'Last then
         raise Constraint_Error with "--param-output-reference requires an output index";
      end if;
      for C of Text (Separator + 1 .. Text'Last) loop
         if C not in '0' .. '9' then
            raise Constraint_Error with "--param-output-reference requires a decimal output index";
         end if;
         Index := Index * 10 + (Character'Pos (C) - Character'Pos ('0'));
         if Index > 65_535 then
            raise Constraint_Error with "--param-output-reference index must be in 0 .. 65535";
         end if;
      end loop;
      return "(con data (Constr 0 [B #" & Text (Text'First .. Separator - 1) &
        ", I" & Natural'Image (Index) & "]))";
   end Reference_Value;

   --------------------
   -- Argument_Value --
   --------------------
   function Argument_Value
     (Arg : Deployment_Argument; Typ : IR.Scalar_Type; Width : IR.Byte_Width;
      Form : Parameter_Form) return String is
      use type IR.Scalar_Type;
      Text : constant String := To_String (Arg.Text);
   begin
      if Typ in IR.Int_Type | IR.Ledger_Type then
         raise Constraint_Error with "integer deployment argument requires --param-integer";
      elsif (Typ = IR.Output_Reference_Type) /= (Arg.Kind = Output_Reference) then
         raise Constraint_Error with "deployment argument type differs from the Ada formal";
      elsif Arg.Kind = Output_Reference then
         if Form /= Plutus_Data then
            raise Constraint_Error with "an output reference requires Plutus Data parameter application";
         end if;
         return Reference_Value (Text);
      elsif Text'Length > 64 or else Text'Length mod 2 /= 0 or else not Hexadecimal (Text) then
         raise Constraint_Error with "--param-bytes requires 0 to 32 hexadecimal bytes";
      elsif Width >= 0 and then Width /= Text'Length / 2 then
         raise Constraint_Error with "--param-bytes length differs from the Ada formal";
      elsif Form = Plutus_Data then
         return "(con data (B #" & Text & "))";
      else
         return "(con bytestring #" & Text & ")";
      end if;
   end Argument_Value;

   ------------
   -- Render --
   ------------
   function Render
     (P : IR.Program; Target : IR.Policy_Context_Kind; Parameters : Parameter_Vectors.Vector;
      Form : Parameter_Form := Inline_Bytes; Allow_Unapplied : Boolean := False; Direct_Bool_Case : Boolean := False; Spending_Only : Boolean := False) return String is
      use IR;
      Policy, Term : Unbounded_String;
      Split : constant Boolean := Direct_Bool_Case and then P.Context = Raw_Transaction;
      --  The first record occupies several IR symbols but one Data argument.
      First_Scalar : constant Positive := P.Datum_Fields + 1;
      Count : constant Integer := P.Parameters - First_Scalar + Boolean'Pos (P.Datum_Fields > 0);

      --------------------
      -- Parameter_Name --
      --------------------
      function Parameter_Name (I : Positive) return String is
        ("deployment" & Ada.Strings.Fixed.Trim (I'Image, Ada.Strings.Both));
   begin
      if (P.Context /= Target and then not (P.Context = Raw_Transaction and Target = Multi)) or else P.Parameters < First_Scalar
        or else P.Result_Type /= Bool_Type or else P.Parameters = 0
        or else P.Symbols (P.Parameters).Typ not in Int_Type | Ledger_Type | Enum_Type | Data_Type
        or else (for some I in First_Scalar .. P.Parameters - 1 => P.Symbols (I).Typ not in Bytes_Type | Output_Reference_Type | Int_Type | Ledger_Type)
      then
         raise Constraint_Error with Ada.Characters.Handling.To_Lower (Target'Image) &
           " entry requires optional leading record, byte, integer or output-reference parameters, an integer, enum or raw Data redeemer, a final " &
           Context_Type_Name (Target) & ", and a Boolean result";
      end if;
      if P.Datum_Fields > 0 and then not Parameters.Is_Empty then
         raise Constraint_Error with "the first deployment argument must use --param-record";
      end if;
      if Parameters.Last_Index > Count or else
         (not Allow_Unapplied and then Parameters.Last_Index /= Count)
      then
         raise Constraint_Error with
           (if Form = Inline_Bytes and then P.Datum_Fields = 0 and then (for all I in First_Scalar .. P.Parameters - 1 => P.Symbols (I).Typ = Bytes_Type)
            then "supply one --param-bytes argument per deployment parameter"
            else "supply one argument per deployment parameter in declaration order");
      end if;
      Policy := +"[";
      Append (Policy, Lowering.Render_Term (P, Output_References_Checked => Form = Plutus_Data, Direct_Bool_Case => Direct_Bool_Case, Spending_Only => Spending_Only, Split_Context => Split));
      if Form = Inline_Bytes then
         for I in 1 .. Parameters.Last_Index loop
            Append (Policy, " " & Argument_Value (Parameters (I), P.Symbols (I).Typ, Width_Of (P, I), Form));
         end loop;
      end if;
      if Form = Plutus_Data then
         if P.Datum_Fields > 0 then
            Append (Policy, " deploymentRecord");
         end if;
         for I in First_Scalar .. P.Parameters - 1 loop
            Append (Policy, " " & Parameter_Name (I));
         end loop;
      end if;
      if Split then
         Append (Policy, " redeemer wrappedTx redeemerData wrappedPurpose]");
      else
         Append (Policy, " redeemer context]");
      end if;
      declare
         Decision : constant String :=
           (if Direct_Bool_Case then "(case " & To_String (Policy) & " (error) (con unit ()))"
            else Require (To_String (Policy), "(con unit ())"));
         Redeemer : constant String :=
           (if P.Symbols (P.Parameters).Typ = Data_Type then Bind ("redeemer", "redeemerData", Decision)
            else Decode_Integer ("redeemerData", "redeemer", Decision, P.Symbols (P.Parameters).Typ));
      begin
         --  Render_Term checks the TxInfo and script purpose through
         --  its final context formal, even when the predicate is a constant.
         Term := +("(lam context " &
           Constructor ("context", "0",
             (if Split then (+"wrappedTx", +"redeemerData", +"wrappedPurpose")
              else (+"", +"redeemerData", +"")), Redeemer, Direct_Bool_Case) & ")");
      end;
      if Form = Plutus_Data then
         --  Aiken and other CIP-57 consumers apply Data constants to the
         --  outside of the script in declared order. Validate each decoded
         --  parameter even if the policy never inspects it.
         for I in reverse First_Scalar .. P.Parameters - 1 loop
            declare
               Name  : constant String := Parameter_Name (I);
               Width : constant Byte_Width := Width_Of (P, I);
            begin
               if P.Symbols (I).Typ in Int_Type | Ledger_Type then
                  Term := +("(lam dataParameter " &
                    Decode_Integer ("dataParameter", Name, To_String (Term), P.Symbols (I).Typ) & ")");
               elsif P.Symbols (I).Typ = Output_Reference_Type then
                  Term := +("(lam dataParameter " &
                    Bind (Name, Checked_Output_Reference ("dataParameter"), To_String (Term)) & ")");
               else
                  Term := +Require
                    ("[(builtin lessThanEqualsInteger) [(builtin lengthOfByteString) " & Name &
                     "] (con integer 32)]", To_String (Term));
                  Term := +("(lam dataParameter " &
                    Bind (Name, Checked_Bytes ("[(builtin unBData) dataParameter]", Width), To_String (Term)) & ")");
               end if;
            end;
         end loop;
         if P.Datum_Fields > 0 then
            Term := +("(lam deploymentRecord " & To_String (Term) & ")");
         end if;
         for I in 1 .. Parameters.Last_Index loop
            Term := +("[" & To_String (Term) & " " &
              Argument_Value (Parameters (I), P.Symbols (I).Typ, Width_Of (P, I), Form) & "]");
         end loop;
      end if;
      return "(program 1.1.0 " & To_String (Term) & ")";
   end Render;
end Compiler.Policy_Wrappers;
