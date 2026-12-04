--  SPDX-License-Identifier: Apache-2.0
--  Unit: Addition_Lowering (spec)
--  Abstract: Defines UPLC emission for adding a nonnegative constant to an
--    Integer.

package Addition_Lowering with SPARK_Mode, Pure is
   --  Emit a closed UPLC 1.0.0 function on signed 32-bit Integer arguments.
   function Render (Addend : Natural) return String;
end Addition_Lowering;
