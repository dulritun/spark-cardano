--  SPDX-License-Identifier: Apache-2.0
--  Unit: Absent (body)
--  Abstract: Exercises the unresolved cross-unit name control.

with Other;

------------
-- Absent --
------------
function Absent (X : Integer) return Integer with SPARK_Mode is
begin
   return Other.Missing (X);
end Absent;
