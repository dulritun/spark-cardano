--  SPDX-License-Identifier: Apache-2.0
--  Unit: Ledger_Matches (body)
--  Abstract: Accepts a spend when the arbitrary-precision datum and redeemer
--    carry the same integer.

with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;

--------------------
-- Ledger_Matches --
--------------------
function Ledger_Matches (Datum, Redeemer : Big_Integer) return Boolean
  with SPARK_Mode
is
begin
   return Datum = Redeemer;
end Ledger_Matches;
