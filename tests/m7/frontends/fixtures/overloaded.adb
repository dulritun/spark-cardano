--  SPDX-License-Identifier: Apache-2.0
--  Unit: Overloaded (body)
--  Abstract: Selects the integer overload in a separate unit.

with Choice;

----------------
-- Overloaded --
----------------
function Overloaded (X : Integer) return Integer with SPARK_Mode is
begin
   return Choice.Adjust (X);
end Overloaded;
