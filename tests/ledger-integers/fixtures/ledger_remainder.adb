--  SPDX-License-Identifier: Apache-2.0
--  Unit: Ledger_Remainder (body)
--  Abstract: Compute the signed Ada remainder of two ledger integers.

with Ada.Numerics.Big_Numbers.Big_Integers; use Ada.Numerics.Big_Numbers.Big_Integers;

----------------------
-- Ledger_Remainder --
----------------------
function Ledger_Remainder (Left, Right : Big_Integer) return Big_Integer
  with SPARK_Mode
is
begin
   return Left rem Right;
end Ledger_Remainder;
