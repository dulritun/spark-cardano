--  SPDX-License-Identifier: Apache-2.0
--  Unit: Ledger_Total (body)
--  Abstract: Exercise unbounded arithmetic, a wide decimal literal, and widening.

with Ada.Numerics.Big_Numbers.Big_Integers; use Ada.Numerics.Big_Numbers.Big_Integers;

------------------
-- Ledger_Total --
------------------
function Ledger_Total (Quantity : Big_Integer; Adjustment : Integer) return Big_Integer
  with SPARK_Mode
is
   Reserve : constant Big_Integer := 18_446_744_073_709_551_615 + 1;
   Offset  : constant Big_Integer := To_Big_Integer (Adjustment);
begin
   return Reserve + (-Quantity) * 10 - Offset;
end Ledger_Total;
