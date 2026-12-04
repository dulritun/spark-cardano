--  SPDX-License-Identifier: Apache-2.0
--  Unit: Illegal (body)
--  Abstract: Exercises rejection of an Ada reference to an undeclared name.

function Illegal (Value : Integer) return Integer with SPARK_Mode is
begin
   return Missing + Value;
end Illegal;
