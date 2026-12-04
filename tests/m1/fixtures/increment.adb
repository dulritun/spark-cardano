--  SPDX-License-Identifier: Apache-2.0
--  Unit: Increment (body)
--  Abstract: Adds one to an integer for differential execution and proof.

function Increment (Value : Integer) return Integer with SPARK_Mode is
begin
   return Value + 1;
end Increment;
