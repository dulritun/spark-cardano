--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Frontend (body)
--  Abstract: Parses supported Ada functions into typed IR and reports errors
--    at their source locations.

with Ada.Characters.Handling;
with Ada.Containers.Indefinite_Hashed_Maps;
with Ada.Containers.Vectors;
with Ada.Strings.Fixed;
with Ada.Strings.Hash;
with Ada.Strings.Unbounded;
with Compiler.Arithmetic;
with Compiler.Lexer;

package body Compiler.Frontend is
   use Compiler.IR;
   use Ada.Strings.Unbounded;

   type Span is record
      First, After : Positive;
   end record;
   package Spans is new Ada.Containers.Vectors (Positive, Span);
   package Name_Map is new Ada.Containers.Indefinite_Hashed_Maps
     (Key_Type => String, Element_Type => Positive, Hash => Ada.Strings.Hash,
      Equivalent_Keys => "=");

   ---------------
   -- Type_Name --
   ---------------
   function Type_Name (T : Scalar_Type) return String is
     (case T is
         when Int_Type    => "integer",
         when Ledger_Type => "Big_Integer",
         when Enum_Type   => "enumeration",
         when Bool_Type   => "boolean",
         when Bytes_Type  => "byte string",
         when Data_Type => "Plutus Data",
         when Output_Reference_Type => "Output_Reference",
         when Transaction_Input_Type => "Transaction_Input",
         when Transaction_Output_Type => "Transaction_Output",
         when Address_Type => "Payment_Address");

   ---------------------
   -- Projection_Name --
   ---------------------
   function Projection_Name (Kind : Ledger_Projection) return String is
     (case Kind is
         when Ref_Id_Op => "transaction_id", when Ref_Index_Op => "index",
         when Input_Reference_Op => "reference", when Input_Resolved_Op => "resolved",
         when Output_Address_Op => "address", when Output_Lovelace_Op => "lovelace",
         when Address_Is_Script_Op => "is_script", when Address_Payment_Hash_Op => "payment_hash",
         when Address_Has_Stake_Op => "has_stake_reference",
         when Address_Has_Credential_Op => "has_stake_credential",
         when Address_Stake_Pointer_Op => "stake_is_pointer",
         when Address_Stake_Script_Op => "stake_is_script",
         when Address_Stake_Hash_Op => "stake_hash",
         when Stake_Slot_Op => "stake_slot",
         when Stake_Tx_Op => "stake_transaction_index",
         when Stake_Cert_Op => "stake_certificate_index");

   ----------------------
   -- Valid_Separators --
   ----------------------
   function Valid_Separators (Text : String) return Boolean is
     (for all I in Text'Range =>
        Text (I) /= '_' or else
          (I > Text'First and then I < Text'Last and then Text (I - 1) /= '_'));

   -------------------
   -- Is_Identifier --
   -------------------
   function Is_Identifier (Text : String) return Boolean is
     (Text'Length > 0 and then Text (Text'First) in 'a' .. 'z'
      and then Valid_Separators (Text)
      and then Text not in
        "abort" | "abs" | "abstract" | "accept" | "access" | "aliased" |
        "all" | "and" | "array" | "at" | "begin" | "body" | "case" |
        "constant" | "declare" | "delay" | "delta" | "digits" | "do" |
        "else" | "elsif" | "end" | "entry" | "exception" | "exit" |
        "for" | "function" | "generic" | "goto" | "if" | "in" |
        "interface" | "is" | "limited" | "loop" | "mod" | "new" | "not" |
        "null" | "of" | "or" | "others" | "out" | "overriding" | "package" |
        "parallel" | "pragma" | "private" | "procedure" | "protected" |
        "raise" | "range" | "record" | "rem" | "renames" | "requeue" |
        "return" | "reverse" | "select" | "separate" | "some" | "subtype" |
        "synchronized" | "tagged" | "task" | "terminate" | "then" | "type" |
        "until" | "use" | "when" | "while" | "with" | "xor");

   type Case_Arm is record
      Condition : Natural;
      Result    : Positive;
   end record;
   package Arm_Vectors is new Ada.Containers.Vectors (Positive, Case_Arm);

   type Component is record
      Name      : Unbounded_String;
      Typ       : Scalar_Type := Int_Type;
      Width     : Byte_Width := -1;
      Nested    : Natural := 0;  --  Index of an earlier record declaration.
      When_Tag  : Integer := -1;
   end record;
   package Components is new Ada.Containers.Vectors (Positive, Component);

   type Record_Schema is record
      Name         : Unbounded_String;
      Discriminant : Unbounded_String;
      Tag_Type     : Scalar_Type := Bool_Type;
      Fields       : Components.Vector;
   end record;
   package Record_Schemas is new Ada.Containers.Vectors (Positive, Record_Schema);
   package Width_Map is new Ada.Containers.Indefinite_Hashed_Maps
     (Key_Type => String, Element_Type => Byte_Width, Hash => Ada.Strings.Hash,
      Equivalent_Keys => "=");

   type Package_Schema is record
      Package_Name : Unbounded_String;
      Generic_Actuals : Literal_Vectors.Vector;
      Generic_Formals : Name_Map.Map;
      Helpers      : Helper_Vectors.Vector;
      Helper_Names : Name_Map.Map;
      Enum_Name    : Unbounded_String;
      Positions    : Name_Map.Map;  --  Indexed from one, in declaration order.
      Datum_Record : Natural := 0;
      Datum_Formal : Unbounded_String;
      Record_Names : Name_Map.Map;
      Records      : Record_Schemas.Vector;
      Byte_Types   : Width_Map.Map;
      --  Byte expressions share one Ada nominal array type. A schema may
      --  declare that type itself or import Cardano.Contexts.Bytes.
      Uses_Context_Bytes : Boolean := False;
   end record;

   ----------------
   -- Parse_Unit --
   ----------------
   procedure Parse_Unit
     (Source, Unit_Name : String; Is_Spec : Boolean;
      Schema : in out Package_Schema; P : out Program; Instance_Of : String := ""; Hydra : Boolean := False)
   is
      Cursor : Positive := 1;
      Current : Span := (1, 1);
      Names : Name_Map.Map;
      Function_Name : Unbounded_String;
      Depth : Natural := 0;
      Max_Nesting : constant := 256;
      With_Ledger : Boolean := False;
      Use_Ledger  : Boolean := False;
      With_Interfaces : Boolean := False;
      Use_Interfaces  : Boolean := False;
      With_Cardano_Contexts : Boolean := False;
      With_Cardano_Crypto : Boolean := False;
      With_Data, With_Transactions : Boolean := False;
      Context_Name : Unbounded_String;
      Last_Byte_Width : Byte_Width := -1;
      With_Schema, With_Template : Boolean := False;
      Use_Schema  : Boolean := False;
      Datum_Name  : Unbounded_String;

      --  A decimal literal may denote either numeric type. Retain the source
      --  span until an enclosing arithmetic operand, result, parameter or
      --  declaration supplies its type. Nodes are in operand-first order.
      type Numeric_Context is record
         Origin   : Span;
         First    : Natural;
         Negative : Boolean;
      end record;
      package Context_Vectors is new Ada.Containers.Vectors (Positive, Numeric_Context);
      Contexts : Context_Vectors.Vector;

      ----------
      -- Text --
      ----------
      function Text (Item : Span) return String is
        (Ada.Characters.Handling.To_Lower (Source (Item.First .. Item.After - 1)));

      -----------
      -- Token --
      -----------
      function Token return String is (Text (Current));

      ----------
      -- Fail --
      ----------
      procedure Fail (Pos : Positive; Message : String) with No_Return is
         Line, Column : Positive := 1;
         -----------
         -- Image --
         -----------
         function Image (Value : Positive) return String is
           (Ada.Strings.Fixed.Trim (Value'Image, Ada.Strings.Both));
      begin
         for I in Source'First .. Pos - 1 loop
            if Source (I) = ASCII.CR then
               Line := Line + 1;
               Column := 1;
            elsif Source (I) = ASCII.LF then
               if I = Source'First or else Source (I - 1) /= ASCII.CR then
                  Line := Line + 1;
               end if;
               Column := 1;
            else
               Column := Column + 1;
            end if;
         end loop;
         raise Source_Error with
           (if Is_Spec then Unit_Name & ".ads:" else "") & Image (Line) &
           ":" & Image (Column) & ": " & Message;
      end Fail;

      -------------------
      -- Enter_Nesting --
      -------------------
      procedure Enter_Nesting (Pos : Positive) is
      begin
         if Depth = Max_Nesting then
            Fail (Pos, "source nesting exceeds frontend limit");
         end if;
         Depth := Depth + 1;
      end Enter_Nesting;

      -------------
      -- Advance --
      -------------
      procedure Advance is
      begin
         Compiler.Lexer.Next (Source, Cursor, Current.First, Current.After);
      end Advance;

      ------------
      -- Expect --
      ------------
      procedure Expect (Word : String) is
      begin
         if Token /= Word then
            Fail (Current.First, "expected '" & Word & "', found '" &
                  (if Current.First = Current.After then "<end of file>" else Token) & "'");
         end if;
         Advance;
      end Expect;

      --------------------
      -- Ledger_Package --
      --------------------
      procedure Ledger_Package is
      begin
         Expect ("ada");
         Expect (".");
         Expect ("numerics");
         Expect (".");
         Expect ("big_numbers");
         Expect (".");
         Expect ("big_integers");
      end Ledger_Package;

      -------------------
      -- Read_Contexts --
      -------------------
      procedure Read_Contexts is
         Is_With : Boolean;
         Is_Type : Boolean;
      begin
         while Token in "with" | "use" loop
            Is_With := Token = "with";
            Advance;
            Is_Type := not Is_With and then Token = "type";
            if Is_Type then
               Advance;
            end if;
            loop
               if Instance_Of /= "" and then Is_With and then Token = Instance_Of then
                  With_Template := True;
                  Advance;
               elsif not Is_Spec and then Schema.Package_Name = Token
                 and then Length (Schema.Package_Name) > 0
               then
                  Advance;
                  if Is_With then
                     With_Schema := True;
                  elsif Is_Type then
                     Expect (".");
                     if not Schema.Record_Names.Contains (Token) and then Schema.Enum_Name /= Token
                       and then not Schema.Byte_Types.Contains (Token)
                     then
                        Fail (Current.First, "unknown type in schema package");
                     end if;
                     Advance;
                  else
                     Use_Schema := True;
                  end if;
               elsif Token = "cardano" then
                  Advance;
                  Expect (".");
                  if Token = "data" then
                     Advance;
                     if Is_With then
                        With_Data := True;
                     elsif Is_Type then
                        Expect (".");
                        Expect ("value");
                     else
                        Fail (Current.First, "qualify Plutus Data operations with Cardano.Data");
                     end if;
                  elsif Token = "transactions" then
                     Advance;
                     if Is_With then
                        With_Transactions := True;
                     elsif Is_Type then
                        Expect (".");
                        if Token not in "output_reference" | "transaction_input" | "transaction_output" | "payment_address" then
                           Fail (Current.First, "unknown transaction view type");
                        end if;
                        Advance;
                     else
                        Fail (Current.First, "qualify transaction projections with Cardano.Transactions");
                     end if;
                  elsif Token = "crypto" then
                     if not Is_With then
                        Fail (Current.First, "qualify cryptographic operations with Cardano.Crypto");
                     end if;
                     Advance;
                     With_Cardano_Crypto := True;
                  else
                     Expect ("contexts");
                     if Is_With then
                        With_Cardano_Contexts := True;
                     elsif Is_Type then
                        Expect (".");
                        if Token not in "bytes" | "key_hash" | "posix_time" then
                           Fail (Current.First, "expected a Cardano.Contexts scalar type");
                        end if;
                        Advance;
                     else
                        Fail (Current.First, "qualify ledger queries with Cardano.Contexts");
                     end if;
                  end if;
               elsif Token = "interfaces" then
                  Advance;
                  if Is_With then
                     With_Interfaces := True;
                  elsif Is_Type then
                     Expect (".");
                     Expect ("unsigned_8");
                  else
                     Use_Interfaces := True;
                  end if;
               else
                  Ledger_Package;
                  if Is_With then
                     With_Ledger := True;
                  elsif Is_Type then
                     Expect (".");
                     Expect ("big_integer");
                  else
                     Use_Ledger := True;
                  end if;
               end if;
               exit when Token /= ",";
               Advance;
            end loop;
            Expect (";");
         end loop;
      end Read_Contexts;

      ---------------------
      -- Following_Token --
      ---------------------
      function Following_Token return String is
         Lookahead : Positive := Cursor;
         Following : Span;
      begin
         Compiler.Lexer.Next (Source, Lookahead, Following.First, Following.After);
         return Text (Following);
      end Following_Token;

      --------------------
      -- Package_Prefix --
      --------------------
      function Package_Prefix (Name : String) return Boolean is
        (Token = Name and then Following_Token = "." and then Datum_Name /= Name
         and then Context_Name /= Name and then Function_Name /= Name and then not Names.Contains (Name));

      -----------------------
      -- Qualified_Cardano --
      -----------------------
      function Qualified_Cardano (Child : String; Visible : Boolean) return Boolean is
         Saved : constant Positive := Cursor;
         Mark : constant Span := Current;
      begin
         if Visible and then Package_Prefix ("cardano") then
            Advance;
            Expect (".");
            if Token = Child then
               Advance;
               Expect (".");
               return True;
            end if;
            Current := Mark;
            Cursor := Saved;
         end if;
         return False;
      end Qualified_Cardano;

      ------------------------
      -- Qualified_Contexts --
      ------------------------
      function Qualified_Contexts return Boolean is
        (Qualified_Cardano ("contexts", With_Cardano_Contexts));

      -------------------
      -- Context_Bytes --
      -------------------
      function Context_Bytes return Byte_Width is
         Is_Key : constant Boolean := Token = "key_hash";
      begin
         if not Schema.Uses_Context_Bytes and then not Schema.Byte_Types.Is_Empty then
            Fail (Current.First, "only one byte array type is supported");
         elsif not Is_Key and then Token /= "bytes" then
            Fail (Current.First, "expected Cardano.Contexts.Bytes or Cardano.Contexts.Key_Hash");
         end if;
         Schema.Uses_Context_Bytes := True;
         Advance;
         return (if Is_Key then 28 else -1);
      end Context_Bytes;

      ----------------------
      -- Qualified_Ledger --
      ----------------------
      function Qualified_Ledger return Boolean is
      begin
         if With_Ledger and then Package_Prefix ("ada") then
            Ledger_Package;
            Expect (".");
            return True;
         end if;
         return False;
      end Qualified_Ledger;

      --------------
      -- New_Name --
      --------------
      function New_Name return Span is
         Item : constant Span := Current;
         Name : constant String := Token;
      begin
         if not Is_Identifier (Name) then
            Fail (Item.First, "expected an Ada identifier");
         elsif Is_Spec and then Schema.Generic_Formals.Contains (Name) then
            Fail (Item.First, "shadowing a generic formal is unsupported");
         elsif not Is_Spec and then Name in "integer" | "boolean" | "true" | "false" then
            Fail (Item.First, "shadowing predefined name '" & Name & "' is unsupported");
         elsif Name = To_String (Function_Name) or else Datum_Name = Name or else Context_Name = Name
           or else Names.Contains (Name)
         then
            Fail (Item.First, "duplicate name '" & Name & "'");
         end if;
         Advance;
         return Item;
      end New_Name;

      ----------------
      -- Name_Group --
      ----------------
      function Name_Group return Spans.Vector is
         Group : Spans.Vector;
      begin
         Group.Append (New_Name);
         while Token = "," loop
            Advance;
            Group.Append (New_Name);
         end loop;
         Expect (":");
         return Group;
      end Name_Group;

      -------------------
      -- Schema_Prefix --
      -------------------
      function Schema_Prefix return Boolean is
        (With_Schema and then Package_Prefix (To_String (Schema.Package_Name)));

      ------------------------
      -- Read_Schema_Member --
      ------------------------
      procedure Read_Schema_Member is
      begin
         Expect (To_String (Schema.Package_Name));
         Expect (".");
      end Read_Schema_Member;

      -------------------------
      -- Policy_Context_Type --
      -------------------------
      function Policy_Context_Type (Name : String) return Context_Kind is
      begin
         for Kind in Policy_Context_Kind loop
            if Name = Ada.Characters.Handling.To_Lower (Context_Type_Name (Kind)) then
               return Kind;
            end if;
         end loop;
         return No_Context;
      end Policy_Context_Type;

      ---------------
      -- Read_Type --
      ---------------
      function Read_Type
        (Already_Selected : Boolean := False; Contexts_Selected : Boolean := False;
         Allow_Views : Boolean := False) return Scalar_Type is
         Selected  : constant Boolean := Already_Selected or else Schema_Prefix;
         Qualified : Boolean := False;
         T : Scalar_Type;
      begin
         Last_Byte_Width := -1;
         if not Selected and then not Contexts_Selected and then Qualified_Cardano ("data", With_Data) then
            Expect ("value");
            return Data_Type;
         elsif not Selected and then not Contexts_Selected and then Qualified_Cardano ("transactions", With_Transactions) then
            if Allow_Views then
               for Kind in Output_Reference_Type .. Address_Type loop
                  if Token = Ada.Characters.Handling.To_Lower (Type_Name (Kind)) then
                     Advance;
                     return Kind;
                  end if;
               end loop;
            end if;
            Fail (Current.First, "transaction views require a typed local constant");
         elsif Contexts_Selected or else (not Selected and then Qualified_Contexts) then
            if Policy_Context_Type (Token) /= No_Context then
               Fail (Current.First, Context_Type_Name (Policy_Context_Type (Token)) &
                 " is only allowed as the final entry formal");
            elsif Token = "spending_context" then
               Fail (Current.First, "Spending_Context is only allowed as the third entry formal");
            elsif Token = "posix_time" then
               Advance;
               return Ledger_Type;
            end if;
            Last_Byte_Width := Context_Bytes;
            return Bytes_Type;
         elsif not Selected and then Package_Prefix ("standard") then
            Advance;
            Expect (".");
            if Token = "integer" then
               Advance;
               return Int_Type;
            end if;
            Expect ("boolean");
            return Bool_Type;
         elsif not Already_Selected and then Selected then
            Read_Schema_Member;
         elsif not Selected then
            Qualified := Qualified_Ledger;
         end if;
         if not Qualified and then Schema.Enum_Name = Token
           and then (Selected or else Is_Spec or else
                      (Use_Schema and then Token not in "integer" | "boolean"))
         then
            T := Enum_Type;
         elsif not Qualified and then Schema.Byte_Types.Contains (Token)
           and then (Selected or else Is_Spec or else
                      (Use_Schema and then Token not in "integer" | "boolean"))
         then
            Last_Byte_Width := Schema.Byte_Types.Element (Token);
            T := Bytes_Type;
         elsif Selected then
            Fail (Current.First, "expected scalar type in schema package");
         elsif (Use_Ledger or else Qualified) and then Token = "big_integer" then
            T := Ledger_Type;
         elsif not Qualified and then Token = "integer" then
            T := Int_Type;
         elsif not Qualified and then Token = "boolean" then
            T := Bool_Type;
         else
            Fail (Current.First, "expected Integer, Boolean, imported Big_Integer, or enumeration type");
         end if;
         Advance;
         return T;
      end Read_Type;

      ----------
      -- Bind --
      ----------
      procedure Bind
        (Item : Span; T : Scalar_Type; Initializer : Natural := 0;
         Selector : Unbounded_String := Null_Unbounded_String; Width : Byte_Width := -1)
      is
         Name : constant String := Text (Item) &
           (if Length (Selector) > 0 then "." & To_String (Selector) else "");
      begin
         if Names.Contains (Name) then
            Fail (Item.First, "duplicate name '" & Name & "'");
         end if;
         P.Symbols.Append (Binding'(To_Unbounded_String (Name), T, Initializer));
         if Width >= 0 then
            while P.Byte_Widths.Last_Index < P.Symbols.Last_Index - 1 loop
               P.Byte_Widths.Append (-1);
            end loop;
            P.Byte_Widths.Append (Width);
         end if;
         Names.Insert (Name, P.Symbols.Last_Index);
      end Bind;

      ------------
      -- Append --
      ------------
      function Append
        (Item : Node; Origin : Span := (1, 1); First : Natural := 0;
         Negative : Boolean := False) return Positive is
      begin
         P.Nodes.Append (Item);
         Contexts.Append (Numeric_Context'(Origin, First, Negative));
         return P.Nodes.Last_Index;
      end Append;

      -------------------
      -- Typed_Literal --
      -------------------
      function Typed_Literal (Info : Numeric_Context; T : Scalar_Type) return Node is
         Digits_Text : constant String := Text (Info.Origin);
         Decimal     : Unbounded_String;
         Parsed      : Compiler.Arithmetic.Checked_Integer;
      begin
         if not Valid_Separators (Digits_Text) then
            Fail (Info.Origin.First, "invalid decimal integer literal");
         end if;
         if T = Int_Type then
            Parsed := Compiler.Lexer.Decimal (Digits_Text, Info.Negative);
            if not Parsed.Valid then
               Fail (Info.Origin.First, "integer literal outside signed 32-bit range");
            end if;
            return (Kind => Int_Literal, Typ => T, Value => Parsed.Value, others => <>);
         end if;
         for C of Digits_Text loop
            if C /= '_' and then (C /= '0' or else Length (Decimal) /= 0) then
               Append (Decimal, C);
            end if;
         end loop;
         if Length (Decimal) = 0 then
            Decimal := To_Unbounded_String ("0");
         elsif Info.Negative then
            Insert (Decimal, 1, "-");
         end if;
         P.Literals.Append (Decimal);
         return (Kind => Big_Literal, Typ => T, Symbol => P.Literals.Last_Index,
                 others => <>);
      end Typed_Literal;

      ----------------------
      -- Typed_Arithmetic --
      ----------------------
      function Typed_Arithmetic (N : Node; Pos : Positive) return Node is
         L : constant Node := P.Nodes.Element (N.A);
         R_Value : Integer := 0;
         Operation : Compiler.Arithmetic.Operation;
         Folded : Compiler.Arithmetic.Checked_Integer;
      begin
         if N.Typ = Ledger_Type then
            return N;
         elsif N.Kind = Div_Op then
            Fail (Pos, "unsupported operator '/' for Integer");
         elsif N.Kind = Rem_Op then
            Fail (Pos, "unsupported operator 'rem' for Integer");
         end if;
         if L.Kind /= Int_Literal or else
           (N.B /= 0 and then P.Nodes.Element (N.B).Kind /= Int_Literal)
         then
            return N;
         end if;
         if N.B /= 0 then
            R_Value := P.Nodes.Element (N.B).Value;
         end if;
         case N.Kind is
            when Add_Op => Operation := Compiler.Arithmetic.Plus;
            when Sub_Op => Operation := Compiler.Arithmetic.Minus;
            when Mul_Op => Operation := Compiler.Arithmetic.Multiply;
            when Neg_Op => Operation := Compiler.Arithmetic.Negation;
            when others => raise Program_Error;
         end case;
         Folded := Compiler.Arithmetic.Fold (Operation, L.Value, R_Value);
         if not Folded.Valid then
            Fail (Pos, "static arithmetic outside signed 32-bit range");
         end if;
         return (Kind => Int_Literal, Typ => Int_Type, Value => Folded.Value, others => <>);
      end Typed_Arithmetic;

      ------------------
      -- Require_Type --
      ------------------
      procedure Require_Type (Expr : Positive; T : Scalar_Type; Pos : Positive) is
         First : constant Natural := Contexts.Element (Expr).First;
         N     : Node;
         Info  : Numeric_Context;
      begin
         if First /= 0 and then T in Int_Type | Ledger_Type then
            --  Resolve each still-untyped node once, bottom up. A flat source
            --  arithmetic chain therefore never recurses to resolve literals.
            for I in First .. Expr loop
               Info := Contexts.Element (I);
               if Info.First /= 0 then
                  N := P.Nodes.Element (I);
                  N.Typ := T;
                  if N.Kind = Int_Literal then
                     N := Typed_Literal (Info, T);
                  elsif N.Kind not in If_Op | Seq_Op then
                     N := Typed_Arithmetic (N, Info.Origin.First);
                  end if;
                  P.Nodes.Replace_Element (I, N);
                  Info.First := 0;
                  Contexts.Replace_Element (I, Info);
               end if;
            end loop;
         end if;
         if P.Nodes.Element (Expr).Typ /= T then
            Fail (Pos, "expected " & Type_Name (T) & ", found " &
                  Type_Name (P.Nodes.Element (Expr).Typ));
         end if;
      end Require_Type;

      ---------------------
      -- Integer_Literal --
      ---------------------
      function Integer_Literal (Negative : Boolean := False) return Positive is
         Origin : constant Span := Current;
      begin
         Advance;
         return Append ((Kind => Int_Literal, Typ => Int_Type, others => <>),
                        Origin, P.Nodes.Last_Index + 1, Negative);
      end Integer_Literal;

      ----------------
      -- Arithmetic --
      ----------------
      function Arithmetic (Op : Op_Kind; Left : Positive; Right : Natural;
                           Pos : Positive) return Positive is
         First : constant Natural := Contexts.Element (Left).First;
         Typ   : Scalar_Type := P.Nodes.Element (Left).Typ;
         N     : Node := (Kind => Op, Typ => Typ, A => Left, B => Right, others => <>);
      begin
         if First /= 0 and then (Right = 0 or else Contexts.Element (Right).First /= 0) then
            return Append (N, (Pos, Pos), First);
         end if;
         if First /= 0 then
            Typ := P.Nodes.Element (Right).Typ;
            Require_Type (Left, Typ, Pos);
            N.Typ := Typ;
         end if;
         if Typ not in Int_Type | Ledger_Type then
            Fail (Pos, "arithmetic requires Integer or Big_Integer");
         elsif Right /= 0 then
            Require_Type (Right, Typ, Pos);
         end if;
         return Append (Typed_Arithmetic (N, Pos));
      end Arithmetic;

      function Expression return Positive;
      function Returning_Statement return Positive;
      procedure Read_Helper_Spec;

      ----------------
      -- Read_Field --
      ----------------
      function Read_Field (Pos : Positive) return Positive is
         Names : constant array (0 .. 17) of Unbounded_String :=
           (To_Unbounded_String ("inputs"),
            To_Unbounded_String ("reference_inputs"),
            To_Unbounded_String ("outputs"),
            To_Unbounded_String ("fee"),
            To_Unbounded_String ("mint"),
            To_Unbounded_String ("certificates"),
            To_Unbounded_String ("withdrawals"),
            To_Unbounded_String ("valid_range"),
            To_Unbounded_String ("required_signers"),
            To_Unbounded_String ("redeemers"),
            To_Unbounded_String ("datums"),
            To_Unbounded_String ("transaction_id"),
            To_Unbounded_String ("votes"),
            To_Unbounded_String ("proposals"),
            To_Unbounded_String ("treasury_amount"),
            To_Unbounded_String ("treasury_donation"),
            To_Unbounded_String ("redeemer"),
            To_Unbounded_String ("script_info"));
         Number : Natural := 0;
      begin
         while Number <= Names'Last and then Names (Number) /= Token loop
            Number := Number + 1;
         end loop;
         if P.Context /= Raw_Transaction or else Number > Names'Last then
            Fail (Pos, "expected a V3 transaction field on its Transaction_Context formal");
         end if;
         Advance;
         Expect ("(");
         Expect (To_String (Context_Name));
         Expect (")");
         return Append ((Kind => Raw_Field_Op, Typ => Data_Type, Value => Number, others => <>));
      end Read_Field;

      ---------------
      -- Read_Data --
      ---------------
      function Read_Data (Pos : Positive) return Positive is
         Kind : Data_Operation := Data_Operation'First;
         Args : array (1 .. 3) of Natural := (others => 0);
      begin
         loop
            declare
               Name : constant String := Ada.Characters.Handling.To_Lower (Kind'Image);
            begin
               exit when Token = Name (Name'First .. Name'Last - 3);
            end;
            if Kind = Data_Operation'Last then
               Fail (Pos, "unknown Cardano.Data operation");
            end if;
            Kind := Data_Operation'Succ (Kind);
         end loop;
         Enter_Nesting (Pos);
         Advance;
         if Data_Arity (Kind) > 0 then
            Expect ("(");
         end if;
         for J in 1 .. Data_Arity (Kind) loop
            if J > 1 then
               Expect (",");
            end if;
            Args (J) := Expression;
            Require_Type (Args (J), Data_Operand (Kind, J), Pos);
         end loop;
         if Data_Arity (Kind) > 0 then
            Expect (")");
         end if;
         Depth := Depth - 1;
         return Append ((Kind => Kind, Typ => Data_Result (Kind), A => Args (1),
                         B => Args (2), C => Args (3), others => <>));
      end Read_Data;

      -----------------
      -- Read_Crypto --
      -----------------
      function Read_Crypto (Pos : Positive) return Positive is
         Kind : Op_Kind;
         First : Positive;
         Second, Third : Natural := 0;
      begin
         if Token = "sha2_256" then
            Kind := SHA2_256_Op;
         elsif Token = "blake2b_224" then
            Kind := Blake2b_224_Op;
         elsif Token = "blake2b_256" then
            Kind := Blake2b_256_Op;
         elsif Token = "verify_ml_dsa_44" then
            if not Hydra then
               Fail (Current.First, "ML-DSA-44 requires a Hydra target");
            end if;
            Kind := Verify_ML_DSA_44_Op;
         elsif Token = "verify_ed25519" then
            Kind := Verify_Ed25519_Op;
         else
            Fail (Current.First, "unknown Cardano.Crypto operation");
         end if;
         Enter_Nesting (Pos);
         Advance;
         Expect ("(");
         First := Expression;
         Require_Type (First, Bytes_Type, Pos);
         if Kind in Verify_Ed25519_Op | Verify_ML_DSA_44_Op then
            Expect (",");
            Second := Expression;
            Require_Type (Second, Bytes_Type, Pos);
            Expect (",");
            Third := Expression;
            Require_Type (Third, Bytes_Type, Pos);
         end if;
         Expect (")");
         Depth := Depth - 1;
         return Append ((Kind => Kind, Typ => (if Kind in Verify_Ed25519_Op | Verify_ML_DSA_44_Op then Bool_Type else Bytes_Type),
                         A => First, B => Second, C => Third, others => <>));
      end Read_Crypto;

      -------------------------
      -- Read_Asset_Quantity --
      -------------------------
      function Read_Asset_Quantity (Pos : Positive) return Positive is
         Output, Policy, Name : Positive;
      begin
         if not Supports (P.Context, Asset_Quantity_Op) then
            Fail (Pos, "asset quantity requires a spending or minting context");
         end if;
         Enter_Nesting (Pos);
         Advance;
         Expect ("(");
         Output := Expression;
         Require_Type (Output, Transaction_Output_Type, Pos);
         Expect (",");
         Policy := Expression;
         Require_Type (Policy, Bytes_Type, Pos);
         Expect (",");
         Name := Expression;
         Require_Type (Name, Bytes_Type, Pos);
         if not Schema.Uses_Context_Bytes and then not Schema.Byte_Types.Is_Empty then
            Fail (Pos, "asset quantity requires Cardano.Contexts.Bytes");
         end if;
         Schema.Uses_Context_Bytes := True;
         Expect (")");
         Depth := Depth - 1;
         return Append ((Kind => Asset_Quantity_Op, Typ => Ledger_Type, A => Output,
                         B => Policy, C => Name, others => <>));
      end Read_Asset_Quantity;

      ------------------------
      -- Read_Context_Query --
      ------------------------
      function Read_Context_Query (Pos : Positive; Transaction_Query : Boolean := False) return Positive is
         Kind : Context_Query;
         Argument : Positive;
         Quantity : Natural := 0;
         Parentheses : Natural := 0;
      begin
         if P.Context = No_Context then
            Fail (Pos, "a ledger query requires a ledger context entry formal");
         end if;
         if Transaction_Query and then Token = "input_at" then
            Kind := Input_At_Op;
         elsif Transaction_Query and then Token = "output_at" then
            Kind := Output_At_Op;
         elsif Transaction_Query and then Token = "own_reference" then
            Kind := Own_Reference_Op;
         elsif Transaction_Query then
            Kind := Consumes_Op;
         elsif Token = "signed_by" then
            Kind := Signed_By_Op;
         elsif Token = "before_deadline" then
            Kind := Before_Deadline_Op;
         elsif Token = "at_or_after" then
            Kind := At_Or_After_Op;
         elsif Token = "pays_own_value_to" then
            Kind := Pays_Own_Value_To_Op;
         elsif Token = "continues_with" then
            Kind := Continues_With_Op;
         elsif Token = "withdraws_exactly" then
            Kind := Withdraws_Exactly_Op;
         elsif Token = "certificate_is" then
            Kind := Certificate_Is_Op;
         elsif Token = "voter_is" then
            Kind := Voter_Is_Op;
         elsif Token = "proposal_is" then
            Kind := Proposal_Is_Op;
         elsif Token = "purpose_is" then
            Kind := Purpose_Is_Op;
         elsif Token = "mints_exactly" then
            Kind := Mints_Exactly_Op;
         else
            Fail (Current.First, "unknown Cardano.Contexts query");
         end if;
         if not Supports (P.Context, Kind) then
            Fail (Pos, "query cannot use this script purpose");
         end if;
         Enter_Nesting (Pos);
         Advance;
         Expect ("(");
         while Token = "(" loop
            Enter_Nesting (Current.First);
            Parentheses := Parentheses + 1;
            Advance;
         end loop;
         if Context_Name /= Token then
            Fail (Current.First, "expected the entry's " &
              Context_Type_Name (P.Context) &
              " formal '" & To_String (Context_Name) & "'");
         end if;
         Advance;
         for I in 1 .. Parentheses loop
            Expect (")");
         end loop;
         Depth := Depth - Parentheses;
         if Kind = Own_Reference_Op then
            Expect (")");
            Depth := Depth - 1;
            return Append ((Kind => Kind, Typ => Query_Result (Kind), others => <>));
         end if;
         Expect (",");
         Argument := Expression;
         if Kind in Signed_By_Op | Pays_Own_Value_To_Op | Mints_Exactly_Op then
            Require_Type (Argument, Bytes_Type, Pos);
            if not Schema.Uses_Context_Bytes then
               Fail (Pos, "ledger byte queries require Cardano.Contexts.Bytes");
            end if;
         elsif Kind in Certificate_Is_Op .. Purpose_Is_Op | Output_At_Op then
            Require_Type (Argument, Int_Type, Pos);
         elsif Kind in Consumes_Op | Input_At_Op then
            Require_Type (Argument, Output_Reference_Type, Pos);
         else
            Require_Type (Argument, Ledger_Type, Pos);
         end if;
         if Kind = Mints_Exactly_Op then
            Expect (",");
            Quantity := Expression;
            Require_Type (Quantity, Ledger_Type, Pos);
         end if;
         Expect (")");
         Depth := Depth - 1;
         return Append ((Kind => Kind, Typ => Query_Result (Kind), A => Argument, B => Quantity, others => <>));
      end Read_Context_Query;

      --------------------
      -- Visible_Helper --
      --------------------
      function Visible_Helper return Natural is
         Lookahead : Positive := Cursor;
         Member    : Span := Current;
      begin
         if Schema.Helpers.Is_Empty then
            return 0;
         elsif Schema_Prefix or else (Is_Spec and then Package_Prefix (To_String (Schema.Package_Name))) then
            Compiler.Lexer.Next (Source, Lookahead, Member.First, Member.After);
            Compiler.Lexer.Next (Source, Lookahead, Member.First, Member.After);
         elsif not (Use_Schema or else Is_Spec) or else Names.Contains (Token)
           or else Function_Name = Token or else Datum_Name = Token
         then
            return 0;
         end if;
         if Schema.Helper_Names.Contains (Text (Member)) then
            return Schema.Helper_Names.Element (Text (Member));
         end if;
         return 0;
      end Visible_Helper;

      ----------------------
      -- Read_Helper_Name --
      ----------------------
      procedure Read_Helper_Name is
      begin
         if Token = Schema.Package_Name and then Following_Token = "." then
            Advance;
            Expect (".");
         end if;
         Advance;
      end Read_Helper_Name;

      ---------------
      -- Read_Fold --
      ---------------
      function Read_Fold (Pos : Positive; Over_Range : Boolean; Search : Boolean := False) return Positive is
         Unique : constant Boolean := Token = "exactly_one";
         Name : constant String := (if Search then Token elsif Over_Range then "Fold_Range" else "Fold_Integers");
         First, Second : Positive;
         Seed : Natural := 0;
         Target : Natural;
      begin
         Enter_Nesting (Pos);
         Advance;
         Expect ("(");
         First := Expression;
         Require_Type (First, (if Over_Range then Ledger_Type else Data_Type), Pos);
         Expect (",");
         Second := Expression;
         Require_Type (Second, (if Search then Data_Type else Ledger_Type), Pos);
         Expect (",");
         if Over_Range then
            Seed := Expression;
            Require_Type (Seed, Ledger_Type, Pos);
            Expect (",");
         end if;
         Target := Visible_Helper;
         if Target = 0 then
            Fail (Current.First, Name & " requires a visible package expression function followed by 'Access");
         elsif Search then
            if not Is_Data_Predicate (Schema.Helpers.Constant_Reference (Target).Element.Code) then
               Fail (Current.First, Name & " requires a function (Value, Value) return Boolean");
            end if;
         elsif not Is_Integer_Combiner (Schema.Helpers.Constant_Reference (Target).Element.Code) then
            Fail (Current.First, Name & " requires a function (Big_Integer, Big_Integer) return Big_Integer");
         end if;
         Read_Helper_Name;
         Expect ("'");
         Expect ("access");
         Expect (")");
         Depth := Depth - 1;
         return Append ((Kind => (if Search then (if Unique then Exactly_One_Op else Find_Op)
                                  elsif Over_Range then Fold_Range_Op else Fold_Integers_Op),
                         Typ => (if Search then (if Unique then Bool_Type else Data_Type) else Ledger_Type), A => First, B => Second, C => Seed,
                         Symbol => Target, others => <>));
      end Read_Fold;

      ----------------------
      -- Read_Helper_Call --
      ----------------------
      function Read_Helper_Call (Target : Positive) return Positive is
         H : Function_Code renames Schema.Helpers.Constant_Reference (Target).Element.Code;
         Args : Argument_Vectors.Vector;
         Pos : constant Positive := Current.First;
         Before : Natural;
      begin
         Enter_Nesting (Pos);
         Read_Helper_Name;
         if H.Parameters > 0 then
            Expect ("(");
            for I in 1 .. H.Parameters loop
               if I > 1 then
                  Expect (",");
               end if;
               declare
                  Actual : constant Positive := Expression;
               begin
                  Require_Type (Actual, H.Symbols.Element (I).Typ, Pos);
                  Args.Append (Actual);
               end;
            end loop;
            Expect (")");
         end if;
         --  Nested calls have finished adding their own arguments.
         Before := P.Arguments.Last_Index;
         P.Arguments.Append_Vector (Args);
         P.Calls.Append (Call_Site'(Target, Before, P.Arguments.Last_Index));
         Depth := Depth - 1;
         return Append ((Kind => Helper_Call, Typ => H.Result_Type,
                         Symbol => P.Calls.Last_Index, others => <>));
      end Read_Helper_Call;

      -------------------
      -- Read_Variable --
      -------------------
      function Read_Variable (Word : String; Pos : Positive) return Positive is
         Name : Unbounded_String := To_Unbounded_String (Word);
      begin
         Advance;
         if Datum_Name = Word then
            if Token /= "." then
               Fail (Pos, "a record datum requires a field selection");
            end if;
            while Token = "." loop
               Advance;
               Append (Name, "." & Token);
               Advance;
            end loop;
         end if;
         if not Names.Contains (To_String (Name)) then
            Fail (Pos, "unbound name '" & To_String (Name) & "'");
         end if;
         return Names.Element (To_String (Name));
      end Read_Variable;

      ------------------------
      -- Read_Enum_Position --
      ------------------------
      function Read_Enum_Position return Positive is
         Selected : constant Boolean := Schema_Prefix;
         Pos      : constant Positive := Current.First;
      begin
         if Selected then
            Read_Schema_Member;
         elsif not Use_Schema or else Names.Contains (Token) or else Datum_Name = Token
           or else Function_Name = Token
         then
            Fail (Pos, "expected a visible enumeration literal");
         end if;
         if not Schema.Positions.Contains (Token) then
            Fail (Current.First, "unknown enumeration literal '" & Token & "'");
         end if;
         declare
            Index : constant Positive := Schema.Positions.Element (Token);
         begin
            Advance;
            return Index;
         end;
      end Read_Enum_Position;

      ---------------------------
      -- Read_Boolean_Position --
      ---------------------------
      function Read_Boolean_Position return Positive is
         Pos : constant Positive := Current.First;
         Value : Positive;
      begin
         if Package_Prefix ("standard") then
            Advance;
            Expect (".");
         end if;
         if Token = "false" then
            Value := 1;
         elsif Token = "true" then
            Value := 2;
         else
            Fail (Pos, "expected a Boolean case choice");
         end if;
         Advance;
         return Value;
      end Read_Boolean_Position;

      ---------------
      -- Read_Case --
      ---------------
      function Read_Case (Statement : Boolean) return Positive is
         Pos : constant Positive := Current.First;
         Arms : Arm_Vectors.Vector;
         Seen : array (1 .. Natural'Max (2, P.Enum_Count)) of Boolean := (others => False);
         Choice_Type : Scalar_Type;
         Count, Covered : Natural := 0;
         Selector, Result : Positive;
         Default_Arm : Boolean := False;
         Fixed_Type : Boolean := False;
         Typ : Scalar_Type := Int_Type;
         First : Natural := 0;
      begin
         Enter_Nesting (Pos);
         Expect ("case");
         Selector := Expression;
         Choice_Type := P.Nodes.Element (Selector).Typ;
         if Choice_Type not in Enum_Type | Bool_Type or else
           P.Nodes.Element (Selector).Kind not in Variable | Enum_Literal | Bool_Literal
         then
            Fail (Pos, "case selector must be a Boolean or enumeration variable or literal");
         end if;
         Count := (if Choice_Type = Bool_Type then 2 else P.Enum_Count);
         Expect ("is");
         loop
            Expect ("when");
            declare
               Condition : Natural := 0;
               Choice, Literal, Equal, Branch : Positive;
            begin
               if Token = "others" then
                  Default_Arm := True;
                  Advance;
               else
                  loop
                     Choice := (if Choice_Type = Bool_Type then Read_Boolean_Position
                                else Read_Enum_Position);
                     if Seen (Choice) then
                        Fail (Pos, "duplicate enumeration case choice");
                     end if;
                     Seen (Choice) := True;
                     Covered := Covered + 1;
                     Literal := Append ((Kind => (if Choice_Type = Bool_Type then Bool_Literal
                                                  else Enum_Literal), Typ => Choice_Type,
                                         Value => Choice - 1, others => <>));
                     Equal := Append ((Kind => Eq_Op, Typ => Bool_Type,
                                       A => Selector, B => Literal, others => <>));
                     if Condition = 0 then
                        Condition := Equal;
                     else
                        Condition := Append ((Kind => Or_Else_Op, Typ => Bool_Type,
                                              A => Condition, B => Equal, others => <>));
                     end if;
                     exit when Token /= "|";
                     Advance;
                  end loop;
               end if;
               Expect ("=>");
               Branch := (if Statement then Returning_Statement else Expression);
               Arms.Append (Case_Arm'(Condition, Branch));
               if Contexts.Element (Branch).First = 0 then
                  if Fixed_Type then
                     Require_Type (Branch, Typ, Pos);
                  else
                     Typ := P.Nodes.Element (Branch).Typ;
                     Fixed_Type := True;
                  end if;
               elsif First = 0 then
                  First := Contexts.Element (Branch).First;
               end if;
            end;
            exit when (if Statement then Token /= "when" else Token /= ",");
            if Default_Arm then
               Fail (Current.First, "others must be the last case alternative");
            end if;
            if not Statement then
               Advance;
            end if;
         end loop;
         if Statement then
            Expect ("end");
            Expect ("case");
            Expect (";");
         end if;
         if not Default_Arm and then Covered /= Count then
            Fail (Pos, "missing enumeration case choice");
         end if;
         if Fixed_Type then
            for Item of Arms loop
               Require_Type (Item.Result, Typ, Pos);
            end loop;
            First := 0;
         end if;
         --  The selector is already a valid enumeration value. Exhaustiveness
         --  makes the last arm unconditional. Only the selected arm executes.
         Result := Arms.Last_Element.Result;
         if Arms.Last_Index = 1 and then not P.Layout.Is_Empty then
            --  A nested discriminant can inhabit only one arm of its parent.
            --  Ada still evaluates the selector in a single-arm case.
            Result := Append ((Kind => Seq_Op, Typ => P.Nodes.Element (Result).Typ,
                               A => Selector, B => Result, others => <>), First => First);
         end if;
         for I in reverse 1 .. Arms.Last_Index - 1 loop
            declare
               Item : constant Case_Arm := Arms.Element (I);
            begin
               Result := Append ((Kind => If_Op, Typ => Typ, A => Item.Condition,
                                  B => Item.Result, C => Result, others => <>),
                                 First => First);
            end;
         end loop;
         Depth := Depth - 1;
         return Result;
      end Read_Case;

      ----------
      -- Atom --
      ----------
      function Atom return Positive is
         Qualified : constant Boolean := Qualified_Ledger;
         Helper : constant Natural := (if Qualified then 0 else Visible_Helper);
         Word : constant String := Token;
         Pos : constant Positive := Current.First;
         Ledger_Name : constant Boolean := Qualified or else
           (Use_Ledger and then Word /= To_String (Function_Name)
            and then Datum_Name /= Word and then not Names.Contains (Word));
         Expr : Positive;
      begin
         if Context_Name = Word and then P.Context /= No_Context then
            Fail (Pos, Context_Type_Name (P.Context) &
              " can only be passed to a Cardano.Contexts query");
         elsif not Qualified and then Qualified_Cardano ("data", With_Data) then
            if Token in "find" | "exactly_one" then
               return Read_Fold (Pos, Over_Range => False, Search => True);
            elsif Token in "fold_integers" | "fold_range" then
               return Read_Fold (Pos, Over_Range => Token = "fold_range");
            end if;
            return Read_Data (Pos);
         elsif not Qualified and then Qualified_Cardano ("transactions", With_Transactions) then
            if Token = "asset_quantity" then
               return Read_Asset_Quantity (Pos);
            elsif Token in "consumes" | "input_at" | "output_at" | "own_reference" then
               return Read_Context_Query (Pos, Transaction_Query => True);
            end if;
            return Read_Field (Pos);
         elsif not Qualified and then Qualified_Cardano ("crypto", With_Cardano_Crypto) then
            return Read_Crypto (Pos);
         elsif not Qualified and then Qualified_Contexts then
            return Read_Context_Query (Pos);
         elsif Ledger_Name and then Word = "big_integer" and then Following_Token = "'" then
            Enter_Nesting (Pos);
            Advance;
            Expect ("'");
            Expect ("(");
            Expr := Expression;
            Require_Type (Expr, Ledger_Type, Pos);
            Expect (")");
            Depth := Depth - 1;
            return Expr;
         elsif Ledger_Name and then Word in "to_big_integer" | "to_integer"
           and then Following_Token = "("
         then
            declare
               Widen : constant Boolean := Word = "to_big_integer";
            begin
               Enter_Nesting (Pos);
               Advance;
               Expect ("(");
               Expr := Expression;
               Require_Type (Expr, (if Widen then Int_Type else Ledger_Type), Pos);
               Expect (")");
               Depth := Depth - 1;
               return Append
                 ((Kind => (if Widen then Widen_Op else Narrow_Op),
                   Typ => (if Widen then Ledger_Type else Int_Type),
                   A => Expr, others => <>));
            end;
         elsif Qualified then
            Fail (Pos, "unsupported member of Ada.Numerics.Big_Numbers.Big_Integers");
         elsif Is_Spec and then Schema.Generic_Formals.Contains (Word) and then not Names.Contains (Word) then
            P.Literals.Append (Schema.Generic_Actuals (Schema.Generic_Formals.Element (Word)));
            Advance;
            return Append ((Kind => Big_Literal, Typ => Ledger_Type,
                            Symbol => P.Literals.Last_Index, others => <>));
         elsif Word = "(" then
            Enter_Nesting (Pos);
            Advance;
            Expr := Expression;
            Expect (")");
            Depth := Depth - 1;
            return Expr;
         elsif Word = "case" then
            return Read_Case (Statement => False);
         elsif Helper /= 0 then
            return Read_Helper_Call (Helper);
         elsif Package_Prefix ("standard") then
            Advance;
            Expect (".");
            if Token = "true" then
               Advance;
               return Append ((Kind => Bool_Literal, Typ => Bool_Type, Value => 1, others => <>));
            end if;
            Expect ("false");
            return Append ((Kind => Bool_Literal, Typ => Bool_Type, Value => 0, others => <>));
         elsif Schema_Prefix or else
           (Use_Schema and then Schema.Positions.Contains (Word)
            and then Word not in "true" | "false" and then Datum_Name /= Word
            and then Function_Name /= Word and then not Names.Contains (Word))
         then
            declare
               Choice : constant Positive := Read_Enum_Position;
            begin
               return Append ((Kind => Enum_Literal, Typ => Enum_Type,
                               Value => Choice - 1, others => <>));
            end;
         elsif Word in "true" | "false" then
            if Use_Schema and then Schema.Positions.Contains (Word) then
               Fail (Pos, "qualify '" & Word & "' with Standard or the enumeration package");
            end if;
            Advance;
            return Append ((Kind => Bool_Literal, Typ => Bool_Type,
                            Value => Boolean'Pos (Word = "true"), others => <>));
         elsif Word'Length > 0 and then Word (Word'First) in '0' .. '9' then
            return Integer_Literal;
         elsif Is_Identifier (Word) then
            declare
               Id : constant Positive := Read_Variable (Word, Pos);
               B : constant Binding := P.Symbols.Element (Id);
            begin
               if B.Initializer /= 0 and then
                 P.Nodes.Element (B.Initializer).Kind = Int_Literal
               then
                  return B.Initializer;
               end if;
               return Append ((Kind => Variable, Typ => B.Typ, Symbol => Id, others => <>));
            end;
         else
            Fail (Pos, "expected a scalar expression");
         end if;
      end Atom;

      ---------------------
      -- Read_Projection --
      ---------------------
      function Read_Projection (Value : Positive) return Positive is
         Typ : constant Scalar_Type := P.Nodes (Value).Typ;
         Field : constant String := Token;
      begin
         for Kind in Ledger_Projection loop
            if Typ = Projection_Operand (Kind) and then Field = Projection_Name (Kind) then
               if Projection_Result (Kind) = Bytes_Type then
                  if not Schema.Uses_Context_Bytes and then not Schema.Byte_Types.Is_Empty then
                     Fail (Current.First, "only one byte array type is supported");
                  end if;
                  Schema.Uses_Context_Bytes := True;
               end if;
               Advance;
               return Append ((Kind => Kind, Typ => Projection_Result (Kind), A => Value, others => <>));
            end if;
         end loop;
         Fail (Current.First, Type_Name (Typ) & " has no supported field '" & Field & "'");
      end Read_Projection;

      -------------
      -- Primary --
      -------------
      function Primary return Positive is
         Expr : Positive := Atom;
      begin
         while Token = "." loop
            Advance;
            Expr := Read_Projection (Expr);
         end loop;
         if Token = "'" and then P.Nodes (Expr).Typ = Bytes_Type then
            Advance;
            Expect ("length");
            Expr := Append ((Kind => Bytes_Length_Op, Typ => Int_Type, A => Expr, others => <>));
         end if;
         return Expr;
      end Primary;

      ------------
      -- Factor --
      ------------
      function Factor return Positive is
         Pos : constant Positive := Current.First;
         Operand : Positive;
      begin
         if Token /= "not" then
            return Primary;
         end if;
         Advance;
         Operand := Primary;
         Require_Type (Operand, Bool_Type, Pos);
         return Append ((Kind => Not_Op, Typ => Bool_Type, A => Operand, others => <>));
      end Factor;

      ----------
      -- Term --
      ----------
      function Term return Positive is
         Left : Positive := Factor;
         Pos, Right : Positive;
         Op : Op_Kind;
      begin
         while Token in "*" | "/" | "rem" loop
            Pos := Current.First;
            Op := (if Token = "*" then Mul_Op elsif Token = "/" then Div_Op else Rem_Op);
            Advance;
            Right := Factor;
            Left := Arithmetic (Op, Left, Right, Pos);
         end loop;
         return Left;
      end Term;

      ---------
      -- Sum --
      ---------
      function Sum return Positive is
         Pos : Positive;
         Left, Right : Positive;
         Negative : Boolean;
         Op : Op_Kind;
      begin
         if Token in "+" | "-" then
            Negative := Token = "-";
            Pos := Current.First;
            Advance;
            --  An isolated signed literal can represent Integer'First. When
            --  a product follows, Ada applies the sign to the entire term.
            if Negative and then Current.First < Current.After
              and then Source (Current.First) in '0' .. '9'
              and then Following_Token not in "*" | "/" | "rem"
            then
               Left := Integer_Literal (Negative => True);
            else
               Left := Term;
               if P.Nodes.Element (Left).Typ not in Int_Type | Ledger_Type then
                  Fail (Pos, "a unary sign requires Integer or Big_Integer");
               end if;
               if Negative then
                  Left := Arithmetic (Neg_Op, Left, 0, Pos);
               end if;
            end if;
         else
            Left := Term;
         end if;
         while Token in "+" | "-" loop
            Pos := Current.First;
            Op := (if Token = "+" then Add_Op else Sub_Op);
            Advance;
            Right := Term;
            Left := Arithmetic (Op, Left, Right, Pos);
         end loop;
         if Token in "**" | "mod" then
            Fail (Current.First, "unsupported operator '" & Token & "'");
         end if;
         return Left;
      end Sum;

      --------------
      -- Relation --
      --------------
      function Relation return Positive is
         Left : constant Positive := Sum;
         Pos : constant Positive := Current.First;
         Word : constant String := Token;
         Right : Positive;
         Op : Op_Kind;
      begin
         if Word = "=" then
            Op := Eq_Op;
         elsif Word = "/=" then
            Op := Ne_Op;
         elsif Word = "<" then
            Op := Lt_Op;
         elsif Word = "<=" then
            Op := Le_Op;
         elsif Word = ">" then
            Op := Gt_Op;
         elsif Word = ">=" then
            Op := Ge_Op;
         else
            return Left;
         end if;
         Advance;
         Right := Sum;
         if Contexts.Element (Left).First /= 0 then
            Require_Type (Left, P.Nodes.Element (Right).Typ, Pos);
         end if;
         Require_Type (Right, P.Nodes.Element (Left).Typ, Pos);
         if P.Nodes.Element (Left).Typ in Ledger_View then
            Fail (Pos, "select fields to compare transaction views");
         elsif Op not in Eq_Op | Ne_Op and then
           P.Nodes.Element (Left).Typ not in Int_Type | Ledger_Type
         then
            Fail (Pos, "ordered comparisons require Integer or Big_Integer");
         end if;
         return Append ((Kind => Op, Typ => Bool_Type, A => Left, B => Right, others => <>));
      end Relation;

      ----------------
      -- Expression --
      ----------------
      function Expression return Positive is
         Left : Positive := Relation;
         Right, Pos : Positive;
         Op : Op_Kind;
         Previous : Op_Kind := And_Then_Op;
         Have_Previous : Boolean := False;
      begin
         while Token in "and" | "or" | "xor" loop
            declare
               Word : constant String := Token;
            begin
               Pos := Current.First;
               Advance;
               if Word = "and" and then Token = "then" then
                  Op := And_Then_Op;
               elsif Word = "or" and then Token = "else" then
                  Op := Or_Else_Op;
               else
                  Fail (Pos, "unsupported logical operator '" & Word & "'");
               end if;
               Advance;
            end;
            if Have_Previous and then Previous /= Op then
               Fail (Pos, "parentheses required for mixed logical operators");
            end if;
            Previous := Op;
            Have_Previous := True;
            Right := Relation;
            Require_Type (Left, Bool_Type, Pos);
            Require_Type (Right, Bool_Type, Pos);
            Left := Append ((Kind => Op, Typ => Bool_Type, A => Left, B => Right,
                             others => <>));
         end loop;
         return Left;
      end Expression;

      -------------------------
      -- Returning_Statement --
      -------------------------
      function Returning_Statement return Positive is
         Pos, Expr, Taken, Alternative : Positive;
      begin
         if Token = "return" then
            Advance;
            Pos := Current.First;
            Expr := Expression;
            Require_Type (Expr, P.Result_Type, Pos);
            Expect (";");
            return Expr;
         elsif Token = "case" then
            return Read_Case (Statement => True);
         elsif Token = "if" then
            Enter_Nesting (Current.First);
            Advance;
            Pos := Current.First;
            Expr := Expression;
            Require_Type (Expr, Bool_Type, Pos);
            Expect ("then");
            Taken := Returning_Statement;
            Expect ("else");
            Alternative := Returning_Statement;
            Expect ("end");
            Expect ("if");
            Expect (";");
            Depth := Depth - 1;
            return Append ((Kind => If_Op, Typ => P.Result_Type,
                            A => Expr, B => Taken, C => Alternative, others => <>));
         else
            Fail (Current.First, "expected a return statement or a returning if statement");
         end if;
      end Returning_Statement;

      ----------------
      -- Byte_Range --
      ----------------
      function Byte_Range return Byte_Width is
         Bound : Compiler.Arithmetic.Checked_Integer;
      begin
         Expect ("1");
         Expect ("..");
         Bound := Compiler.Lexer.Decimal (Token, False);
         if not Bound.Valid then
            Fail (Current.First, "expected a nonnegative static byte length");
         end if;
         Advance;
         return Bound.Value;
      end Byte_Range;

      ----------------
      -- Byte_Array --
      ----------------
      procedure Byte_Array (Name : Unbounded_String) is
         Width : Byte_Width := -1;
      begin
         if not Schema.Byte_Types.Is_Empty or else Schema.Uses_Context_Bytes then
            Fail (Current.First, "only one byte array type is supported");
         end if;
         Expect ("array");
         Expect ("(");
         if Token = "1" then
            Width := Byte_Range;
         else
            if Token = "standard" then
               Advance;
               Expect (".");
            elsif Schema.Enum_Name = "positive" or else Schema.Record_Names.Contains ("positive") then
               Fail (Current.First, "byte arrays require Standard.Positive indexes");
            end if;
            Expect ("positive");
            Expect ("range");
            if Token = "<>" then
               Advance;
            else
               Width := Byte_Range;
            end if;
         end if;
         Expect (")");
         Expect ("of");
         if With_Interfaces and then Token = "interfaces" then
            Advance;
            Expect (".");
         elsif not Use_Interfaces or else Schema.Enum_Name = "unsigned_8"
           or else Schema.Record_Names.Contains ("unsigned_8")
           or else Schema.Byte_Types.Contains ("unsigned_8")
         then
            Fail (Current.First, "byte arrays require Interfaces.Unsigned_8 elements");
         end if;
         Expect ("unsigned_8");
         Schema.Byte_Types.Insert (To_String (Name), Width);
      end Byte_Array;

      ------------------
      -- Byte_Subtype --
      ------------------
      procedure Byte_Subtype is
         Item : Span;
         Width : Byte_Width;
      begin
         Expect ("subtype");
         Item := New_Name;
         Expect ("is");
         if Qualified_Contexts then
            Width := Context_Bytes;
         elsif not Schema.Byte_Types.Contains (Token) then
            Fail (Current.First, "expected a byte array type");
         else
            Width := Schema.Byte_Types.Element (Token);
            Advance;
         end if;
         if Token = "(" then
            if Width >= 0 then
               Fail (Current.First, "expected an unconstrained byte array type");
            end if;
            Advance;
            Width := Byte_Range;
            Expect (")");
         end if;
         Schema.Byte_Types.Insert (Text (Item), Width);
      end Byte_Subtype;

      ----------------------
      -- Read_Enumeration --
      ----------------------
      procedure Read_Enumeration (Name : Unbounded_String) is
      begin
         if Length (Schema.Enum_Name) /= 0 then
            Fail (Current.First, "only one enumeration type is supported");
         end if;
         Schema.Enum_Name := Name;
         Expect ("(");
         loop
            declare
               Item : constant Span := New_Name;
               Word : constant String := Text (Item);
            begin
               if Schema.Positions.Contains (Word) then
                  Fail (Item.First, "duplicate enumeration literal '" & Word & "'");
               end if;
               Schema.Positions.Insert (Word, Natural (Schema.Positions.Length) + 1);
            end;
            exit when Token /= ",";
            Advance;
         end loop;
         Expect (")");
      end Read_Enumeration;

      -----------------
      -- Variant_Tag --
      -----------------
      function Variant_Tag (T : Scalar_Type) return Natural is
         Tag : Natural;
      begin
         if T = Enum_Type and then Schema.Positions.Contains (Token) then
            Tag := Schema.Positions.Element (Token) - 1;
         elsif T = Bool_Type and then Token in "false" | "true" then
            Tag := Boolean'Pos (Token = "true");
         else
            Fail (Current.First, "expected a literal of the discriminant type");
         end if;
         Advance;
         return Tag;
      end Variant_Tag;

      -----------------
      -- Read_Record --
      -----------------
      procedure Read_Record (Name : Unbounded_String) is
         Def : Record_Schema;
         Names_Seen : Name_Map.Map;

         --------------------
         -- Component_List --
         --------------------
         procedure Component_List (Tag : Integer) is
         begin
            while Is_Identifier (Token) loop
               declare
                  Group : constant Spans.Vector := Name_Group;
                  C : Component := (When_Tag => Tag, others => <>);
               begin
                  if Schema.Record_Names.Contains (Token) then
                     C.Nested := Schema.Record_Names.Element (Token);
                     Advance;
                  else
                     C.Typ := Read_Type;
                     C.Width := Last_Byte_Width;
                     if C.Typ not in Int_Type | Ledger_Type | Bytes_Type then
                        Fail (Group.First_Element.First,
                              "record fields must be Integer or Big_Integer, byte strings, or records");
                     end if;
                     if C.Typ = Bytes_Type and then C.Width < 0 then
                        Fail (Group.First_Element.First, "byte array components need a fixed-length subtype");
                     end if;
                  end if;
                  Expect (";");
                  for Item of Group loop
                     if Names_Seen.Contains (Text (Item)) then
                        Fail (Item.First, "duplicate record component");
                     end if;
                     Names_Seen.Insert (Text (Item), 1);
                     C.Name := To_Unbounded_String (Text (Item));
                     Def.Fields.Append (C);
                  end loop;
               end;
            end loop;
         end Component_List;
      begin
         if Token = "(" then
            Advance;
            Def.Discriminant := To_Unbounded_String (Text (New_Name));
            Names_Seen.Insert (To_String (Def.Discriminant), 1);
            Expect (":");
            Def.Tag_Type := Read_Type;
            if Def.Tag_Type not in Bool_Type | Enum_Type then
               Fail (Current.First, "a discriminant must be Boolean or an enumeration");
            end if;
            if Token = ":=" then
               Advance;
               declare
                  Default_Tag : constant Natural := Variant_Tag (Def.Tag_Type);
                  pragma Unreferenced (Default_Tag);
               begin
                  null;
               end;
            end if;
            Expect (")");
         end if;
         Expect ("is");
         Expect ("record");
         Component_List (-1);
         if Length (Def.Discriminant) /= 0 then
            Expect ("case");
            Expect (To_String (Def.Discriminant));
            Expect ("is");
            declare
               Count : constant Positive := (if Def.Tag_Type = Bool_Type then 2
                                             else Natural (Schema.Positions.Length));
               Covered : array (0 .. Count - 1) of Boolean := (others => False);
               Tag : Natural;
            begin
               while Token = "when" loop
                  Advance;
                  if Token = "others" then
                     Advance;
                     Expect ("=>");
                     if Token = "null" then
                        Advance;
                        Expect (";");
                     else
                        declare
                           Missing : Natural := 0;
                        begin
                           Tag := 0;
                           for I in Covered'Range loop
                              if not Covered (I) then
                                 Missing := Missing + 1;
                                 Tag := I;
                              end if;
                           end loop;
                           if Missing /= 1 then
                              Fail (Current.First, "a variant field requires a single constructor tag");
                           end if;
                           Component_List (Tag);
                        end;
                     end if;
                     Covered := (others => True);
                     exit;
                  end if;
                  Tag := Variant_Tag (Def.Tag_Type);
                  if Covered (Tag) then
                     Fail (Current.First, "duplicate variant alternative");
                  end if;
                  Covered (Tag) := True;
                  Expect ("=>");
                  if Token = "null" then
                     Advance;
                     Expect (";");
                  else
                     Component_List (Tag);
                  end if;
               end loop;
               if (for some Present of Covered => not Present) then
                  Fail (Current.First, "missing variant alternative");
               end if;
            end;
            Expect ("end");
            Expect ("case");
            Expect (";");
         elsif Def.Fields.Is_Empty then
            Fail (Current.First, "a record datum needs at least one field");
         end if;
         Expect ("end");
         Expect ("record");
         Def.Name := Name;
         Schema.Records.Append (Def);
         Schema.Record_Names.Insert (To_String (Name), Schema.Records.Last_Index);
      end Read_Record;

      -------------------
      -- Read_Instance --
      -------------------
      procedure Read_Instance is
         Negative : Boolean;
         Literal : Node;
      begin
         if not With_Template then
            Fail (Current.First, "the package instance must import its generic template");
         end if;
         Expect ("package");
         Expect (Unit_Name);
         Expect ("is");
         Expect ("new");
         Expect (Instance_Of);
         Expect ("(");
         loop
            Negative := Token = "-";
            if Token in "+" | "-" then
               Advance;
            end if;
            if Current.First = Current.After or else Source (Current.First) not in '0' .. '9' then
               Fail (Current.First, "expected a positional decimal generic actual");
            end if;
            Literal := Typed_Literal ((Current, 0, Negative), Ledger_Type);
            Schema.Generic_Actuals.Append (P.Literals (Literal.Symbol));
            Advance;
            exit when Token /= ",";
            Advance;
         end loop;
         Expect (")");
         Expect (";");
         if Current.First /= Current.After then
            Fail (Current.First, "unexpected text after generic package instance");
         end if;
      end Read_Instance;

      ------------------
      -- Read_Formals --
      ------------------
      procedure Read_Formals is
         Group : Spans.Vector;
         Position : Natural := 0;
      begin
         Expect ("generic");
         while Token /= "package" loop
            Group := Name_Group;
            if Token = "in" then
               Advance;
            end if;
            if Read_Type /= Ledger_Type then
               Fail (Current.First, "generic formal objects must be Big_Integer");
            end if;
            for Item of Group loop
               Position := Position + 1;
               if Position > Schema.Generic_Actuals.Last_Index then
                  Fail (Item.First, "missing generic actual");
               elsif Schema.Generic_Formals.Contains (Text (Item)) then
                  Fail (Item.First, "duplicate generic formal");
               elsif Text (Item) in "true" | "false" | "integer" | "boolean" | "big_integer"
                 | "to_integer" | "to_big_integer" | "standard" | "cardano" | "ada"
               then
                  Fail (Item.First, "a generic formal must not hide a predefined name");
               end if;
               Schema.Generic_Formals.Insert (Text (Item), Position);
            end loop;
            Expect (";");
         end loop;
         if Position /= Schema.Generic_Actuals.Last_Index then
            Fail (Current.First, "too many generic actuals");
         end if;
      end Read_Formals;

      -----------------
      -- Read_Schema --
      -----------------
      procedure Read_Schema is
      begin
         if not Schema.Generic_Actuals.Is_Empty then
            Read_Formals;
         end if;
         Expect ("package");
         Schema.Package_Name := To_Unbounded_String (Text (New_Name));
         if Schema.Package_Name /= Unit_Name then
            Fail (Current.First, "schema package name does not match its GNAT filename");
         end if;
         if Token = "with" then
            Advance;
            Expect ("spark_mode");
         end if;
         Expect ("is");
         Read_Contexts;
         while Token in "type" | "subtype" | "function" loop
            if Token = "function" then
               Read_Helper_Spec;
            elsif Token = "subtype" then
               Byte_Subtype;
               Expect (";");
            else
               Advance;
               declare
                  Name : constant Unbounded_String := To_Unbounded_String (Text (New_Name));
               begin
                  if Token = "is" and then Following_Token in "(" | "array" then
                     Advance;
                     if Token = "array" then
                        Byte_Array (Name);
                     else
                        Read_Enumeration (Name);
                     end if;
                  else
                     Read_Record (Name);
                  end if;
               end;
               Expect (";");
            end if;
         end loop;
         --  Earlier helpers may have been parsed before the one enumeration
         --  was declared. All compiled bodies belong to this package schema.
         for H of Schema.Helpers loop
            H.Code.Enum_Count := Natural (Schema.Positions.Length);
         end loop;
         Expect ("end");
         if Token /= ";" then
            Expect (Unit_Name);
         end if;
         Expect (";");
         if Current.First /= Current.After then
            Fail (Current.First, "unexpected text after schema package");
         end if;
      end Read_Schema;

      -----------------
      -- Bind_Record --
      -----------------
      procedure Bind_Record (Formal : Span; Def_Id : Positive) is
         --  Expanding nested types makes each scalar selector a distinct IR
         --  binding. Bound both depth and size before duplicating shared types.
         Max_Layout_Nodes : constant := 1_024;
         Max_Layout_Depth : constant := 32;

         ----------------
         -- Add_Record --
         ----------------
         procedure Add_Record
           (Id : Positive; Prefix : Unbounded_String; Parent : Natural;
            Tag : Integer; Level : Positive)
         is
            Def : Record_Schema renames Schema.Records.Constant_Reference (Id).Element.all;
            Slot : constant Positive := P.Layout.Last_Index + 1;
            Item : Layout_Node := (Kind => Record_Field, Parent => Parent,
                                   When_Tag => Tag, Symbol => 0);
         begin
            if Level > Max_Layout_Depth or else Slot > Max_Layout_Nodes then
               Fail (Formal.First, "expanded record exceeds the compiler layout limit");
            end if;
            if Length (Def.Discriminant) /= 0 then
               Bind (Formal, Def.Tag_Type, Selector => Prefix & Def.Discriminant);
               Item.Kind := Variant_Field;
               Item.Symbol := P.Symbols.Last_Index;
            end if;
            P.Layout.Append (Item);
            for Field of Def.Fields loop
               declare
                  Path : constant Unbounded_String := Prefix & Field.Name;
               begin
                  if Field.Nested /= 0 then
                     Add_Record (Field.Nested, Path & ".", Slot, Field.When_Tag, Level + 1);
                  else
                     if P.Layout.Last_Index = Max_Layout_Nodes then
                        Fail (Formal.First, "expanded record exceeds the compiler layout limit");
                     end if;
                     Bind (Formal, Field.Typ, Selector => Path, Width => Field.Width);
                     P.Layout.Append (Layout_Node'(Kind => Scalar_Field, Parent => Slot,
                                      When_Tag => Field.When_Tag, Symbol => P.Symbols.Last_Index));
                  end if;
               end;
            end loop;
         end Add_Record;

         Def : Record_Schema renames Schema.Records.Constant_Reference (Def_Id).Element.all;
      begin
         Datum_Name := To_Unbounded_String (Text (Formal));
         Schema.Datum_Record := Def_Id;
         Schema.Datum_Formal := Datum_Name;
         if Length (Def.Discriminant) = 0 and then
           (for all F of Def.Fields => F.Nested = 0 and then F.Typ in Int_Type | Ledger_Type)
         then
            --  Preserve the calling convention and serialized bytes for the
            --  original flat integer-record profile.
            for Field of Def.Fields loop
               Bind (Formal, Field.Typ, Selector => Field.Name);
            end loop;
         else
            Add_Record (Def_Id, Null_Unbounded_String, 0, -1, 1);
         end if;
         P.Datum_Fields := P.Symbols.Last_Index;
      end Bind_Record;

      ----------------
      -- Parameters --
      ----------------
      procedure Parameters is
         Group : Spans.Vector;
         T : Scalar_Type;
         Selected, Contexts_Selected : Boolean;
      begin
         if Token /= "(" then
            return;
         end if;
         Advance;
         loop
            if P.Context /= No_Context then
               Fail (Current.First, "a ledger context must be the last formal");
            end if;
            Group := Name_Group;
            if Token = "in" then
               Advance;
            end if;
            Selected := Schema_Prefix;
            if Selected then
               Read_Schema_Member;
            end if;
            Contexts_Selected := not Selected and then Qualified_Contexts;
            if not Selected and then not Contexts_Selected and then Qualified_Cardano ("transactions", With_Transactions) then
               if Token = "output_reference" then
                  Advance;
                  for Item of Group loop
                     Bind (Item, Output_Reference_Type);
                  end loop;
               elsif Token in "transaction_input" | "transaction_output" | "payment_address" then
                  Fail (Current.First, "transaction views require a typed local constant");
               else
                  Expect ("transaction_context");
                  if Is_Spec or else Group.Last_Index /= 1 or else P.Datum_Fields = P.Symbols.Last_Index then
                     Fail (Current.First, "Transaction_Context requires a redeemer before the final entry formal");
                  end if;
                  Context_Name := To_Unbounded_String (Text (Group.First_Element));
                  P.Context := Raw_Transaction;
               end if;
            elsif Contexts_Selected and then Token = "spending_context" then
               if Is_Spec or else Group.Last_Index /= 1 or else
                 (if P.Datum_Fields = 0 then P.Symbols.Last_Index /= 2
                  else P.Symbols.Last_Index - P.Datum_Fields /= 1)
               then
                  Fail (Current.First, "Spending_Context must be the third entry formal, after datum and redeemer");
               end if;
               Context_Name := To_Unbounded_String (Text (Group.First_Element));
               P.Context := Spending;
               Advance;
            elsif Contexts_Selected and then Policy_Context_Type (Token) /= No_Context then
               if Is_Spec or else Group.Last_Index /= 1 or else P.Datum_Fields = P.Symbols.Last_Index
               then
                  Fail (Current.First, Context_Type_Name (Policy_Context_Type (Token)) &
                    " requires a redeemer before the final entry formal");
               end if;
               Context_Name := To_Unbounded_String (Text (Group.First_Element));
               P.Context := Policy_Context_Type (Token);
               Advance;
            elsif not Contexts_Selected and then Schema.Record_Names.Contains (Token) and then
              (Selected or else (Use_Schema and then Token not in "integer" | "boolean"))
            then
               if not P.Symbols.Is_Empty or else Group.Last_Index /= 1 then
                  Fail (Current.First, "a record datum or deployment record must be the first parameter on its own");
               end if;
               Bind_Record (Group.First_Element, Schema.Record_Names.Element (Token));
               Advance;
            else
               T := Read_Type (Already_Selected => Selected, Contexts_Selected => Contexts_Selected);
               for Item of Group loop
                  Bind (Item, T, Width => Last_Byte_Width);
               end loop;
            end if;
            exit when Token /= ";";
            Advance;
         end loop;
         Expect (")");
         P.Parameters := Natural (P.Symbols.Length);
      end Parameters;

      ------------------
      -- Declarations --
      ------------------
      procedure Declarations is
         Item : Span;
         T : Scalar_Type;
         Width : Byte_Width;
         Pos, Initializer : Positive;
      begin
         while Token /= "begin" loop
            Item := New_Name;
            Expect (":");
            Expect ("constant");
            T := Read_Type (Allow_Views => True);
            Width := Last_Byte_Width;
            Expect (":=");
            Pos := Current.First;
            Initializer := Expression;
            Require_Type (Initializer, T, Pos);
            Expect (";");
            Bind (Item, T, Initializer, Width => Width);
         end loop;
      end Declarations;

      ----------------------
      -- Read_Helper_Spec --
      ----------------------
      procedure Read_Helper_Spec is
         Start : constant Positive := Current.First;
         Name : Unbounded_String;
      begin
         Expect ("function");
         Name := To_Unbounded_String (Text (New_Name));
         if Schema.Helper_Names.Contains (To_String (Name)) or else
           Schema.Positions.Contains (To_String (Name)) or else
           To_String (Name) in "true" | "false" | "integer" | "boolean" |
             "big_integer" | "to_integer" | "to_big_integer"
         then
            Fail (Start, "overloaded or predefined helper names are unsupported");
         end if;
         P := (others => <>);
         P.Enum_Count := Natural (Schema.Positions.Length);
         Contexts.Clear;
         Names.Clear;
         Function_Name := Name;
         --  Earlier declarations are directly visible inside their package.
         Use_Schema := True;
         With_Schema := True;
         Parameters;
         for Formal of P.Symbols loop
            if To_String (Formal.Name) in "true" | "false" | "integer" | "boolean"
            then
               Fail (Start, "helper formals must not shadow predefined names");
            end if;
         end loop;
         if P.Datum_Fields /= 0 then
            Fail (Start, "a helper formal must be a scalar");
         end if;
         Expect ("return");
         P.Result_Type := Read_Type;
         P.Result_Width := Last_Byte_Width;
         Expect ("is");
         Expect ("(");
         P.Root := Expression;
         Require_Type (P.Root, P.Result_Type, Start);
         Expect (")");
         Expect (";");
         Schema.Helpers.Append (Helper_Definition'(Name, Function_Code (P)));
         Schema.Helper_Names.Insert (To_String (Name), Schema.Helpers.Last_Index);
         Function_Name := Null_Unbounded_String;
         Use_Schema := False;
         With_Schema := False;
         Names.Clear;
      end Read_Helper_Spec;
   begin
      P := (others => <>);
      if Source'First /= 1 or else Source'Last not in 0 .. Positive'Last - 1 then
         raise Source_Error with "source exceeds compiler indexing range";
      end if;
      for I in Source'Range loop
         if not Compiler.Lexer.Valid_Character (Source (I)) then
            Fail (I, "expected printable ASCII or a tab");
         end if;
      end loop;
      Advance;
      Read_Contexts;
      if Instance_Of /= "" then
         Read_Instance;
         return;
      elsif Is_Spec then
         Read_Schema;
         return;
      end if;
      P.Enum_Count := Natural (Schema.Positions.Length);
      Expect ("function");
      declare
         Item : constant Span := New_Name;
      begin
         Function_Name := To_Unbounded_String (Text (Item));
         if Function_Name /= Unit_Name then
            Fail (Item.First, "expected GNAT source filename '" & To_String (Function_Name) & ".adb'");
         end if;
      end;
      Parameters;
      Expect ("return");
      P.Result_Type := Read_Type;
      P.Result_Width := Last_Byte_Width;
      if Token = "with" then
         Advance;
         Expect ("spark_mode");
      end if;
      Expect ("is");
      Declarations;
      Expect ("begin");
      P.Root := Returning_Statement;
      Expect ("end");
      if Token /= ";" then
         Expect (To_String (Function_Name));
      end if;
      Expect (";");
      if Current.First /= Current.After then
         Fail (Current.First, "unexpected text after function");
      end if;
   end Parse_Unit;

   -------------------
   -- Wire_Metadata --
   -------------------
   function Wire_Metadata (Schema : Package_Schema; P : Program) return Unbounded_String is
      use type Name_Map.Cursor;
      Target : constant Blueprint_Target_Kind := Blueprint_Target (P.Context);
      Result : Unbounded_String;

      --  Names are normalized ASCII Ada identifiers from the lexer. Strings
      --  requiring JSON escaping cannot enter this metadata.
      ------------
      -- Quoted --
      ------------
      function Quoted (Name : Unbounded_String) return String is
        ('"' & To_String (Name) & '"');

      -----------------
      -- Type_Fields --
      -----------------
      function Type_Fields (T : Scalar_Type; Width : Byte_Width) return String is
        ("""type"":" & (case T is
            when Int_Type => """int32""", when Ledger_Type => """integer""",
            when Bytes_Type => """bytes"",""width"":" & Integer'Image (Width),
            when Enum_Type => """enum""",
            when Data_Type => """data""",
            when Output_Reference_Type => """output_reference""",
            when Ledger_View => raise Program_Error with "internal ledger view in external schema",
            when Bool_Type => """boolean"""));

      ------------
      -- Formal --
      ------------
      function Formal (I : Positive) return String is
        ("{""name"":" & Quoted (P.Symbols (I).Name) & "," &
         Type_Fields (P.Symbols (I).Typ, Width_Of (P, I)) & "}");

   begin
      if Target in Policy_Context_Kind then
         Append (Result, "{""purpose"":" &
                 (case Policy_Context_Kind (Target) is
                     when Minting    => """mint""",
                     when Rewarding  => """withdraw""",
                     when Certifying => """publish""",
                     when Voting     => """vote""",
                     when Proposing  => """propose""",
                     when Multi      => """else""") & ",""parameters"":[");
         if Schema.Datum_Record /= 0 then
            Append (Result, "{""name"":" & Quoted (Schema.Datum_Formal) & ",""record"":" &
                      Natural'Image (Schema.Datum_Record) & "}");
         end if;
         for I in P.Datum_Fields + 1 .. P.Parameters - 1 loop
            if I > 1 then
               Append (Result, ",");
            end if;
            Append (Result, Formal (I));
         end loop;
         Append (Result, "]");
      else
         Append (Result, "{""purpose"":""spend"",""datum"":" &
                   (if Schema.Datum_Record = 0 then Formal (1) else
                      "{""name"":" & Quoted (Schema.Datum_Formal) & ",""record"":" &
                      Natural'Image (Schema.Datum_Record) & "}"));
      end if;
      Append (Result, ",""redeemer"":" & Formal (P.Parameters) & ",""enumName"":" & Quoted (Schema.Enum_Name) &
                ",""enum"":{");
      for Pos in Schema.Positions.Iterate loop
         if Pos /= Schema.Positions.First then
            Append (Result, ",");
         end if;
         Append (Result, '"' & Name_Map.Key (Pos) & """:" & Integer'Image (Name_Map.Element (Pos) - 1));
      end loop;
      Append (Result, "},""package"":" & Quoted (Schema.Package_Name) & ",""records"":[");
      for I in 1 .. Schema.Records.Last_Index loop
         declare
            Def : Record_Schema renames Schema.Records.Constant_Reference (I).Element.all;
         begin
            if I > 1 then
               Append (Result, ",");
            end if;
            Append (Result, "{""name"":" & Quoted (Def.Name) & ",""tags"":" &
                    (if Length (Def.Discriminant) = 0 then "null"
                     elsif Def.Tag_Type = Bool_Type then """boolean""" else """enum""") &
                    ",""fields"":[");
            for J in 1 .. Def.Fields.Last_Index loop
               declare
                  F : Component renames Def.Fields.Constant_Reference (J).Element.all;
               begin
                  if J > 1 then
                     Append (Result, ",");
                  end if;
                  Append (Result, "{""name"":" & Quoted (F.Name) & ",""tag"":" & Integer'Image (F.When_Tag) &
                          (if F.Nested = 0 then "," & Type_Fields (F.Typ, F.Width)
                           else ",""record"":" & Natural'Image (F.Nested)) & "}");
               end;
            end loop;
            Append (Result, "]}");
         end;
      end loop;
      Append (Result, "]}");
      return Result;
   end Wire_Metadata;

   -----------
   -- Parse --
   -----------
   procedure Parse
     (Source, Unit_Name : String; P : out Program;
      Spec_Source : String := ""; Spec_Unit : String := "";
      Wire_Schema : access Unbounded_String := null;
      Generic_Source : String := ""; Generic_Unit : String := ""; Hydra : Boolean := False)
   is
      Schema : Package_Schema;
   begin
      if Generic_Unit /= "" then
         if Spec_Unit = "" then
            raise Source_Error with "a generic template requires a package instance";
         end if;
         Parse_Unit (Spec_Source, Spec_Unit, True, Schema, P, Instance_Of => Generic_Unit, Hydra => Hydra);
         Parse_Unit (Generic_Source, Generic_Unit, True, Schema, P, Hydra => Hydra);
         Schema.Package_Name := To_Unbounded_String (Spec_Unit);
      elsif Spec_Unit /= "" then
         Parse_Unit (Spec_Source, Spec_Unit, True, Schema, P, Hydra => Hydra);
      end if;
      Parse_Unit (Source, Unit_Name, False, Schema, P, Hydra => Hydra);
      P.Helpers := Schema.Helpers;
      if Wire_Schema /= null and then P.Parameters > 0 then
         Wire_Schema.all := Wire_Metadata (Schema, P);
      end if;
   end Parse;
end Compiler.Frontend;
