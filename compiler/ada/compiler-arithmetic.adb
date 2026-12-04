--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Arithmetic (body)
--  Abstract: Evaluates static integer arithmetic and detects results outside
--    the Integer range.

package body Compiler.Arithmetic with SPARK_Mode is
   pragma Compile_Time_Error
     (Integer'First /= -(2 ** 31) or else Integer'Last /= 2 ** 31 - 1
      or else Long_Long_Integer'First > -(2 ** 62)
      or else Long_Long_Integer'Last < 2 ** 62,
      "M1 requires a signed 32-bit Integer and a wider arithmetic type");

   ----------
   -- Fold --
   ----------
   function Fold (Op : Operation; Left, Right : Integer) return Checked_Integer is
      Result : constant Long_Long_Integer := Mathematical_Result (Op, Left, Right);
   begin
      if Result in Long_Long_Integer (Integer'First) .. Long_Long_Integer (Integer'Last) then
         return (Valid => True, Value => Integer (Result));
      end if;
      return (Valid => False, Value => 0);
   end Fold;
end Compiler.Arithmetic;
