--  SPDX-License-Identifier: Apache-2.0
--  Unit: Negate (body)
--  Abstract: Exercises unary integer negation at the signed range boundaries.

function Negate (Value : Integer) return Integer with SPARK_Mode is
begin
   return -Value;
end Negate;
