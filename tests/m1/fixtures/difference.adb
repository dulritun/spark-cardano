--  SPDX-License-Identifier: Apache-2.0
--  Unit: Difference (body)
--  Abstract: Returns the signed difference stored in a local constant.

function Difference (Left : Integer; Right : Integer) return Integer with SPARK_Mode is
   Delta_Value : constant Integer := Left - Right;
begin
   return Delta_Value;
end Difference;
