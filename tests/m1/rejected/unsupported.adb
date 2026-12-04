--  SPDX-License-Identifier: Apache-2.0
--  Unit: Unsupported (body)
--  Abstract: Exercises rejection of the unsupported integer division operator.

function Unsupported (Value : Integer) return Integer with SPARK_Mode is
begin
   return Value / 2;
end Unsupported;
