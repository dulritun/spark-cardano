--  SPDX-License-Identifier: Apache-2.0
--  Unit: Ledger_Round_Trip (body)
--  Abstract: Widen a signed Integer and narrow it back to its source value.

with Ada.Numerics.Big_Numbers.Big_Integers; use Ada.Numerics.Big_Numbers.Big_Integers;

-----------------------
-- Ledger_Round_Trip --
-----------------------
function Ledger_Round_Trip (Value : Integer) return Integer with SPARK_Mode is
begin
   return To_Integer (To_Big_Integer (Value));
end Ledger_Round_Trip;
