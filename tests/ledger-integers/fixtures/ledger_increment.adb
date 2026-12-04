--  SPDX-License-Identifier: Apache-2.0
--  Unit: Ledger_Increment (body)
--  Abstract: Check a bounded source operation before widening its result.

with Ada.Numerics.Big_Numbers.Big_Integers; use Ada.Numerics.Big_Numbers.Big_Integers;

----------------------
-- Ledger_Increment --
----------------------
function Ledger_Increment (Value : Integer) return Big_Integer with SPARK_Mode is
begin
   return To_Big_Integer (Value + 1);
end Ledger_Increment;
