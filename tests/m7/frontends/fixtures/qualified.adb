--  SPDX-License-Identifier: Apache-2.0
--  Unit: Qualified (body)
--  Abstract: Selects the same function name in two distinct packages.

with Choice;
with Other;

---------------
-- Qualified --
---------------
function Qualified (X : Integer) return Integer with SPARK_Mode is
begin
   return Choice.Adjust (Other.Adjust (X));
end Qualified;
