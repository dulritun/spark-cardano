--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Arithmetic (spec)
--  Abstract: Defines checked integer operations for folding constant
--    expressions.

package Compiler.Arithmetic with SPARK_Mode, Pure is
   type Operation is (Plus, Minus, Multiply, Negation);

   type Checked_Integer is record
      Valid : Boolean;
      Value : Integer;
   end record;

   function Mathematical_Result
     (Op : Operation; Left, Right : Integer) return Long_Long_Integer is
     (case Op is
         when Plus     => Long_Long_Integer (Left) + Long_Long_Integer (Right),
         when Minus    => Long_Long_Integer (Left) - Long_Long_Integer (Right),
         when Multiply => Long_Long_Integer (Left) * Long_Long_Integer (Right),
         when Negation => -Long_Long_Integer (Left));

   function Fold (Op : Operation; Left, Right : Integer) return Checked_Integer
     with Post =>
       Fold'Result.Valid =
         (Mathematical_Result (Op, Left, Right) in
            Long_Long_Integer (Integer'First) .. Long_Long_Integer (Integer'Last))
       and then (if Fold'Result.Valid then
                   Long_Long_Integer (Fold'Result.Value) =
                     Mathematical_Result (Op, Left, Right)
                 else Fold'Result.Value = 0);
end Compiler.Arithmetic;
