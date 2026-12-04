--  SPDX-License-Identifier: Apache-2.0
--  Unit: Ledger_Narrow (body)
--  Abstract: Exercise checked narrowing in a selected or skipped branch.

with Ada.Numerics.Big_Numbers.Big_Integers; use Ada.Numerics.Big_Numbers.Big_Integers;

-------------------
-- Ledger_Narrow --
-------------------
function Ledger_Narrow (Value : Big_Integer; Take : Boolean) return Integer
  with SPARK_Mode
is
begin
   if Take then
      return To_Integer (Value);
   else
      return 0;
   end if;
end Ledger_Narrow;
