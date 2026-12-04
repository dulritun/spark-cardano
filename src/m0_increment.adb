--  SPDX-License-Identifier: Apache-2.0
--  Unit: M0_Increment (body)
--  Abstract: Implements integer increment for the native SPARK baseline.

package body M0_Increment with SPARK_Mode is
   function Increment (Value : Integer) return Integer is
   begin
      return Value + 1;
   end Increment;
end M0_Increment;
