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
     (if T = Int_Type then "integer" else "boolean");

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

   -----------
   -- Parse --
   -----------
   procedure Parse (Source, Unit_Name : String; P : out Program) is
      Cursor : Positive := 1;
      Current : Span := (1, 1);
      Names : Name_Map.Map;
      Function_Name : Unbounded_String;
      Depth : Natural := 0;
      Max_Nesting : constant := 256;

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
         raise Source_Error with Image (Line) & ":" & Image (Column) & ": " & Message;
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

      --------------
      -- New_Name --
      --------------
      function New_Name return Span is
         Item : constant Span := Current;
         Name : constant String := Token;
      begin
         if not Is_Identifier (Name) then
            Fail (Item.First, "expected an Ada identifier");
         elsif Name in "integer" | "boolean" | "true" | "false" then
            Fail (Item.First, "shadowing predefined name '" & Name & "' is unsupported");
         elsif Name = To_String (Function_Name) or else Names.Contains (Name) then
            Fail (Item.First, "duplicate name '" & Name & "'");
         end if;
         Advance;
         return Item;
      end New_Name;

      ---------------
      -- Read_Type --
      ---------------
      function Read_Type return Scalar_Type is
         T : Scalar_Type;
      begin
         if Token = "integer" then
            T := Int_Type;
         elsif Token = "boolean" then
            T := Bool_Type;
         else
            Fail (Current.First, "expected type Integer or Boolean");
         end if;
         Advance;
         return T;
      end Read_Type;

      ----------
      -- Bind --
      ----------
      procedure Bind (Item : Span; T : Scalar_Type; Initializer : Natural := 0) is
         Name : constant String := Text (Item);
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
      function Append (Item : Node) return Positive is
      begin
         P.Nodes.Append (Item);
         return P.Nodes.Last_Index;
      end Append;

      ------------------
      -- Require_Type --
      ------------------
      procedure Require_Type (Expr : Positive; T : Scalar_Type; Pos : Positive) is
         Actual : constant Scalar_Type := P.Nodes.Element (Expr).Typ;
      begin
         if Actual /= T then
            Fail (Pos, "expected " & Type_Name (T) & ", found " & Type_Name (Actual));
         end if;
      end Require_Type;

      ---------------------
      -- Integer_Literal --
      ---------------------
      function Integer_Literal (Negative : Boolean := False) return Positive is
         Parsed : constant Compiler.Arithmetic.Checked_Integer := Compiler.Lexer.Decimal (Token, Negative);
      begin
         if not Parsed.Valid then
            if not Valid_Separators (Token) then
               Fail (Current.First, "invalid decimal integer literal");
            end if;
            Fail (Current.First, "integer literal outside signed 32-bit range");
         end if;
         Advance;
         return Append ((Kind => Int_Literal, Typ => Int_Type,
                         Value => Parsed.Value, others => <>));
      end Integer_Literal;

      ----------------
      -- Arithmetic --
      ----------------
      function Arithmetic (Op : Op_Kind; Left : Positive; Right : Natural;
                           Pos : Positive) return Positive is
         L : constant Node := P.Nodes.Element (Left);
         Static : Boolean := L.Kind = Int_Literal;
         R_Value : Integer := 0;
         Fold_Op : Compiler.Arithmetic.Operation;
      begin
         Require_Type (Left, Int_Type, Pos);
         if Right /= 0 then
            Require_Type (Right, Int_Type, Pos);
            Static := Static and then P.Nodes.Element (Right).Kind = Int_Literal;
            R_Value := P.Nodes.Element (Right).Value;
         end if;
         if Static then
            case Op is
               when Add_Op => Fold_Op := Compiler.Arithmetic.Plus;
               when Sub_Op => Fold_Op := Compiler.Arithmetic.Minus;
               when Mul_Op => Fold_Op := Compiler.Arithmetic.Multiply;
               when Neg_Op => Fold_Op := Compiler.Arithmetic.Negation;
               when others => raise Program_Error;
            end case;
            declare
               Result : constant Compiler.Arithmetic.Checked_Integer :=
                 Compiler.Arithmetic.Fold (Fold_Op, L.Value, R_Value);
            begin
               if not Result.Valid then
                  Fail (Pos, "static arithmetic outside signed 32-bit range");
               end if;
               return Append ((Kind => Int_Literal, Typ => Int_Type,
                               Value => Result.Value, others => <>));
            end;
         end if;
         return Append ((Kind => Op, Typ => Int_Type, A => Left, B => Right, others => <>));
      end Arithmetic;

      function Expression return Positive;

      -------------
      -- Primary --
      -------------
      function Primary return Positive is
         Word : constant String := Token;
         Pos : constant Positive := Current.First;
         Expr : Positive;
      begin
         if Word = "(" then
            Enter_Nesting (Pos);
            Advance;
            Expr := Expression;
            Expect (")");
            Depth := Depth - 1;
            return Expr;
         elsif Word in "true" | "false" then
            Advance;
            return Append ((Kind => Bool_Literal, Typ => Bool_Type,
                            Value => Boolean'Pos (Word = "true"), others => <>));
         elsif Word'Length > 0 and then Word (Word'First) in '0' .. '9' then
            return Integer_Literal;
         elsif Is_Identifier (Word) then
            if not Names.Contains (Word) then
               Fail (Pos, "unbound name '" & Word & "'");
            end if;
            Advance;
            declare
               Id : constant Positive := Names.Element (Word);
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
      begin
         while Token = "*" loop
            Pos := Current.First;
            Advance;
            Right := Factor;
            Left := Arithmetic (Mul_Op, Left, Right, Pos);
         end loop;
         return Left;
      end Term;

      -------------------------
      -- Followed_By_Product --
      -------------------------
      function Followed_By_Product return Boolean is
         Lookahead : Positive := Cursor;
         Following : Span;
      begin
         Compiler.Lexer.Next (Source, Lookahead, Following.First, Following.After);
         return Text (Following) = "*";
      end Followed_By_Product;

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
              and then Source (Current.First) in '0' .. '9' and then not Followed_By_Product
            then
               Left := Integer_Literal (Negative => True);
            else
               Left := Term;
               Require_Type (Left, Int_Type, Pos);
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
         if Token in "/" | "**" | "mod" | "rem" then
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
         Require_Type (Right, P.Nodes.Element (Left).Typ, Pos);
         if Op not in Eq_Op | Ne_Op then
            Require_Type (Left, Int_Type, Pos);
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

      ----------------
      -- Parameters --
      ----------------
      procedure Parameters is
         Group : Spans.Vector;
         T : Scalar_Type;
      begin
         if Token /= "(" then
            return;
         end if;
         Advance;
         loop
            Group.Clear;
            Group.Append (New_Name);
            while Token = "," loop
               Advance;
               Group.Append (New_Name);
            end loop;
            Expect (":");
            if Token = "in" then
               Advance;
            end if;
            T := Read_Type;
            for Item of Group loop
               Bind (Item, T);
            end loop;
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
   end Parse;
end Compiler.Frontend;
