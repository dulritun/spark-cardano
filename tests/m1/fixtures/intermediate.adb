--  SPDX-License-Identifier: Apache-2.0
--  Unit: Intermediate (body)
--  Abstract: Checks overflow in an increment followed by a decrement.

function Intermediate (Value : Integer) return Integer with SPARK_Mode is
begin
   return (Value + 1) - 1;
end Intermediate;
