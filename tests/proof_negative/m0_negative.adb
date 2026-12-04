--  SPDX-License-Identifier: Apache-2.0
--  Unit: M0_Negative (body)
--  Abstract: Returns the input unchanged to trigger a postcondition failure.

package body M0_Negative with SPARK_Mode is
   function Negate (Value : Boolean) return Boolean is
   begin
      -- Deliberately violate the postcondition to exercise the proof gate.
      return Value;
   end Negate;
end M0_Negative;
