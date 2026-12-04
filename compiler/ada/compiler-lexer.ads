--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Lexer (spec)
--  Abstract: Defines token scanning and checked decimal conversion for the Ada
--    frontend.

with Compiler.Arithmetic;

package Compiler.Lexer with SPARK_Mode, Pure is
   function Valid_Character (C : Character) return Boolean is
     (C in ' ' .. '~' or else C in ASCII.HT | ASCII.LF | ASCII.CR);

   --  Skip whitespace and comments. Cursor and the exclusive token end may
   --  point one byte past the source. At EOF First = After = Cursor.
   procedure Next (Source : String; Cursor : in out Positive;
                   First, After : out Positive)
     with Pre => Source'First = 1 and then Source'Last in 0 .. Positive'Last - 1
                 and then Cursor <= Source'Last + 1,
          Post => Cursor = After and then First >= Cursor'Old
                  and then First <= After and then After <= Source'Last + 1
                  and then (if First = After then After = Source'Last + 1);

   function Decimal (Text : String; Negative : Boolean)
     return Compiler.Arithmetic.Checked_Integer
     with Post => (if Decimal'Result.Valid then
                     (if Negative then Decimal'Result.Value <= 0
                      else Decimal'Result.Value >= 0)
                   else Decimal'Result.Value = 0);
end Compiler.Lexer;
