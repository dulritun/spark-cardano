--  SPDX-License-Identifier: Apache-2.0
--  Unit: Eager_Local (body)
--  Abstract: Exercises overflow in an unused local constant's initializer.

function Eager_Local (Value : Integer) return Integer with SPARK_Mode is
   Unused : constant Integer := Value + 1;
begin
   return Value;
end Eager_Local;
