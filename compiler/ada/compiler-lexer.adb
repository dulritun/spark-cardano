--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Lexer (body)
--  Abstract: Scans Ada source into token spans and decodes signed decimal
--    literals.

package body Compiler.Lexer with SPARK_Mode is
   ------------
   -- Letter --
   ------------
   function Letter (C : Character) return Boolean is
     (C in 'a' .. 'z' or else C in 'A' .. 'Z');

   -----------------
   -- White_Space --
   -----------------
   function White_Space (C : Character) return Boolean is
     (C in ' ' | ASCII.HT | ASCII.LF | ASCII.CR);

   ----------
   -- Next --
   ----------
   procedure Next (Source : String; Cursor : in out Positive;
                   First, After : out Positive) is
      Last : constant Natural := Source'Last;
      P    : Positive := Cursor;
   begin
      while P <= Last loop
         pragma Loop_Invariant (P >= Cursor and then P <= Last + 1);
         pragma Loop_Variant (Increases => P);
         if White_Space (Source (P)) then
            P := P + 1;
         elsif P < Last and then Source (P .. P + 1) = "--" then
            P := P + 2;
            while P <= Last and then Source (P) not in ASCII.CR | ASCII.LF loop
               pragma Loop_Invariant (P >= P'Loop_Entry and then P <= Last + 1);
               pragma Loop_Variant (Increases => P);
               P := P + 1;
            end loop;
         else
            exit;
         end if;
      end loop;
      First := P;
      if P <= Last then
         P := P + 1;
         if Letter (Source (First)) then
            while P <= Last and then
              (Letter (Source (P)) or else Source (P) in '0' .. '9' | '_')
            loop
               pragma Loop_Invariant (P > First and then P <= Last + 1);
               pragma Loop_Variant (Increases => P);
               P := P + 1;
            end loop;
         elsif Source (First) in '0' .. '9' then
            while P <= Last and then Source (P) in '0' .. '9' | '_' loop
               pragma Loop_Invariant (P > First and then P <= Last + 1);
               pragma Loop_Variant (Increases => P);
               P := P + 1;
            end loop;
         elsif P <= Last and then
           ((Source (First) in ':' | '/' | '<' | '>' and then Source (P) = '=')
            or else Source (First .. P) in "**" | "=>" | ".." | "<>")
         then
            P := P + 1;
         end if;
      end if;
      After := P;
      Cursor := P;
   end Next;

   -------------
   -- Decimal --
   -------------
   function Decimal (Text : String; Negative : Boolean)
     return Compiler.Arithmetic.Checked_Integer
   is
      Magnitude : Long_Long_Integer := 0;
      Limit : constant Long_Long_Integer :=
        (if Negative then -Long_Long_Integer (Integer'First)
         else Long_Long_Integer (Integer'Last));
      Previous_Digit : Boolean := False;
   begin
      for C of Text loop
         pragma Loop_Invariant (Magnitude in 0 .. Limit);
         if C in '0' .. '9' then
            declare
               Digit : constant Long_Long_Integer := Character'Pos (C) - Character'Pos ('0');
            begin
               Magnitude := Magnitude * 10 + Digit;
               if Magnitude > Limit then
                  return (Valid => False, Value => 0);
               end if;
            end;
            Previous_Digit := True;
         elsif C = '_' and then Previous_Digit then
            Previous_Digit := False;
         else
            return (Valid => False, Value => 0);
         end if;
      end loop;
      if not Previous_Digit then
         return (Valid => False, Value => 0);
      end if;
      return (Valid => True, Value => Integer (if Negative then -Magnitude else Magnitude));
   end Decimal;
end Compiler.Lexer;
