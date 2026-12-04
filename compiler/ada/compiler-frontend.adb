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
         when Bool_Type   => "boolean");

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

   type Package_Schema is record
      Package_Name : Unbounded_String;
      Record_Name  : Unbounded_String;
      Enum_Name    : Unbounded_String;
      Positions    : Name_Map.Map;  --  Indexed from one, in declaration order.
      Fields       : Binding_Vectors.Vector;
   end record;

   ----------------
   -- Parse_Unit --
   ----------------
   procedure Parse_Unit
     (Source, Unit_Name : String; Is_Spec : Boolean;
      Schema : in out Package_Schema; P : out Program)
   is
      Cursor : Positive := 1;
      Current : Span := (1, 1);
      Names : Name_Map.Map;
      Function_Name : Unbounded_String;
      Depth : Natural := 0;
      Max_Nesting : constant := 256;
      With_Ledger : Boolean := False;
      Use_Ledger  : Boolean := False;
      With_Schema : Boolean := False;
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
               if not Is_Spec and then Schema.Package_Name = Token
                 and then Length (Schema.Package_Name) > 0
               then
                  Advance;
                  if Is_With then
                     With_Schema := True;
                  elsif Is_Type then
                     Expect (".");
                     if Schema.Record_Name /= Token and then Schema.Enum_Name /= Token then
                        Fail (Current.First, "unknown type in schema package");
                     end if;
                     Advance;
                  else
                     Use_Schema := True;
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
         and then Function_Name /= Name and then not Names.Contains (Name));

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
         elsif not Is_Spec and then Name in "integer" | "boolean" | "true" | "false" then
            Fail (Item.First, "shadowing predefined name '" & Name & "' is unsupported");
         elsif Name = To_String (Function_Name) or else Datum_Name = Name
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

      ---------------
      -- Read_Type --
      ---------------
      function Read_Type (Already_Selected : Boolean := False) return Scalar_Type is
         Selected  : constant Boolean := Already_Selected or else Schema_Prefix;
         Qualified : Boolean := False;
         T : Scalar_Type;
      begin
         if not Selected and then Package_Prefix ("standard") then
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
         elsif Selected then
            Fail (Current.First, "expected enumeration type in scalar expression");
         elsif Is_Spec and then Schema.Record_Name = Token then
            Fail (Current.First, "nested record fields are unsupported");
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
         Selector : Unbounded_String := Null_Unbounded_String)
      is
         Name : constant String := Text (Item) &
           (if Length (Selector) > 0 then "." & To_String (Selector) else "");
      begin
         if Names.Contains (Name) then
            Fail (Item.First, "duplicate name '" & Name & "'");
         end if;
         P.Symbols.Append (Binding'(To_Unbounded_String (Name), T, Initializer));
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
                  elsif N.Kind /= If_Op then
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
            Advance;
            Append (Name, "." & Token);
            Advance;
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

      ---------------------
      -- Case_Expression --
      ---------------------
      function Case_Expression return Positive is
         Pos : constant Positive := Current.First;
         Arms : Arm_Vectors.Vector;
         Seen : array (1 .. P.Enum_Count) of Boolean := (others => False);
         Covered : Natural := 0;
         Selector, Result : Positive;
         Default_Arm : Boolean := False;
         Fixed_Type : Boolean := False;
         Typ : Scalar_Type := Int_Type;
         First : Natural := 0;
      begin
         Enter_Nesting (Pos);
         Expect ("case");
         Selector := Expression;
         Require_Type (Selector, Enum_Type, Pos);
         if P.Nodes.Element (Selector).Kind not in Variable | Enum_Literal then
            Fail (Pos, "case selector must be an enumeration variable or literal");
         end if;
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
                     Choice := Read_Enum_Position;
                     if Seen (Choice) then
                        Fail (Pos, "duplicate enumeration case choice");
                     end if;
                     Seen (Choice) := True;
                     Covered := Covered + 1;
                     Literal := Append ((Kind => Enum_Literal, Typ => Enum_Type,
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
               Branch := Expression;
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
            exit when Token /= ",";
            if Default_Arm then
               Fail (Current.First, "others must be the last case alternative");
            end if;
            Advance;
         end loop;
         if not Default_Arm and then Covered /= P.Enum_Count then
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
      end Case_Expression;

      -------------
      -- Primary --
      -------------
      function Primary return Positive is
         Qualified : constant Boolean := Qualified_Ledger;
         Word : constant String := Token;
         Pos : constant Positive := Current.First;
         Ledger_Name : constant Boolean := Qualified or else
           (Use_Ledger and then Word /= To_String (Function_Name)
            and then Datum_Name /= Word and then not Names.Contains (Word));
         Expr : Positive;
      begin
         if Ledger_Name and then Word = "big_integer" and then Following_Token = "'" then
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
         elsif Word = "(" then
            Enter_Nesting (Pos);
            Advance;
            Expr := Expression;
            Expect (")");
            Depth := Depth - 1;
            return Expr;
         elsif Word = "case" then
            return Case_Expression;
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
         if Op not in Eq_Op | Ne_Op and then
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

      -----------------
      -- Read_Schema --
      -----------------
      procedure Read_Schema is
         Group : Spans.Vector;
         T : Scalar_Type;
      begin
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
         loop
            Expect ("type");
            declare
               Name : constant Unbounded_String := To_Unbounded_String (Text (New_Name));
            begin
               Expect ("is");
               if Token = "(" then
                  if Length (Schema.Enum_Name) /= 0 then
                     Fail (Current.First, "only one enumeration type is supported");
                  end if;
                  Schema.Enum_Name := Name;
                  Advance;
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
               else
                  Expect ("record");
                  if Length (Schema.Record_Name) /= 0 then
                     Fail (Current.First, "only one record datum type is supported");
                  end if;
                  Schema.Record_Name := Name;
                  while Token /= "end" loop
                     Group := Name_Group;
                     T := Read_Type;
                     if T not in Int_Type | Ledger_Type then
                        Fail (Group.First_Element.First,
                              "record fields must be Integer or Big_Integer");
                     end if;
                     Expect (";");
                     for Item of Group loop
                        Bind (Item, T);
                     end loop;
                  end loop;
                  if P.Symbols.Is_Empty then
                     Fail (Current.First, "a record datum needs at least one integer field");
                  end if;
                  --  Keep all components in declaration order, including unused fields.
                  Binding_Vectors.Move (Schema.Fields, P.Symbols);
                  Names.Clear;
                  Expect ("end");
                  Expect ("record");
               end if;
            end;
            Expect (";");
            exit when Token /= "type";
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

      ----------------
      -- Parameters --
      ----------------
      procedure Parameters is
         Group : Spans.Vector;
         T : Scalar_Type;
         Selected : Boolean;
      begin
         if Token /= "(" then
            return;
         end if;
         Advance;
         loop
            Group := Name_Group;
            if Token = "in" then
               Advance;
            end if;
            Selected := Schema_Prefix;
            if Selected then
               Read_Schema_Member;
            end if;
            if Schema.Record_Name = Token and then
              (Selected or else (Use_Schema and then Token not in "integer" | "boolean"))
            then
               if not P.Symbols.Is_Empty or else Group.Last_Index /= 1 then
                  Fail (Current.First, "a record datum must be the first parameter on its own");
               end if;
               Advance;
               Datum_Name := To_Unbounded_String (Text (Group.First_Element));
               for Field of Schema.Fields loop
                  Bind (Group.First_Element, Field.Typ, Selector => Field.Name);
               end loop;
               P.Datum_Fields := P.Symbols.Last_Index;
            else
               T := Read_Type (Already_Selected => Selected);
               for Item of Group loop
                  Bind (Item, T);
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
         Pos, Initializer : Positive;
      begin
         while Token /= "begin" loop
            Item := New_Name;
            Expect (":");
            Expect ("constant");
            T := Read_Type;
            Expect (":=");
            Pos := Current.First;
            Initializer := Expression;
            Require_Type (Initializer, T, Pos);
            Expect (";");
            Bind (Item, T, Initializer);
         end loop;
      end Declarations;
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
      if Is_Spec then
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

   -----------
   -- Parse --
   -----------
   procedure Parse
     (Source, Unit_Name : String; P : out Program;
      Spec_Source : String := ""; Spec_Unit : String := "")
   is
      Schema : Package_Schema;
   begin
      if Spec_Unit /= "" then
         Parse_Unit (Spec_Source, Spec_Unit, True, Schema, P);
      end if;
      Parse_Unit (Source, Unit_Name, False, Schema, P);
   end Parse;
end Compiler.Frontend;
