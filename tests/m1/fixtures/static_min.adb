--  SPDX-License-Identifier: Apache-2.0
--  Unit: Static_Min (body)
--  Abstract: Computes the minimum signed 32-bit value through local constants.

function Static_Min return Integer with SPARK_Mode is
   Lower_Bound : constant Integer := -2_147_483_648;
   First_Value : constant Integer := Lower_Bound + (+0);
begin
   return First_Value;
end Static_Min;
