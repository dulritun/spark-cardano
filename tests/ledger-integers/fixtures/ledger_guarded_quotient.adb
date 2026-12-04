--  SPDX-License-Identifier: Apache-2.0
--  Unit: Ledger_Guarded_Quotient (body)
--  Abstract: Evaluate a ledger-integer division only when the caller requests it.

with Ada.Numerics.Big_Numbers.Big_Integers; use Ada.Numerics.Big_Numbers.Big_Integers;

-----------------------------
-- Ledger_Guarded_Quotient --
-----------------------------
function Ledger_Guarded_Quotient (Check_Ratio : Boolean; Left, Right : Big_Integer)
  return Boolean with SPARK_Mode
is
begin
   return Check_Ratio and then Left / Right > 0;
end Ledger_Guarded_Quotient;
