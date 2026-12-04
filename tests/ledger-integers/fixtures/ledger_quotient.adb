--  SPDX-License-Identifier: Apache-2.0
--  Unit: Ledger_Quotient (body)
--  Abstract: Divide two ledger integers with Ada's truncation towards zero.

with Ada.Numerics.Big_Numbers.Big_Integers; use Ada.Numerics.Big_Numbers.Big_Integers;

---------------------
-- Ledger_Quotient --
---------------------
function Ledger_Quotient (Left, Right : Big_Integer) return Big_Integer
  with SPARK_Mode
is
begin
   return Left / Right;
end Ledger_Quotient;
