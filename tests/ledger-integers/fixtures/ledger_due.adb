--  SPDX-License-Identifier: Apache-2.0
--  Unit: Ledger_Due (body)
--  Abstract: Check a millisecond deadline and a multi-billion-lovelace payout.

with Ada.Numerics.Big_Numbers.Big_Integers; use Ada.Numerics.Big_Numbers.Big_Integers;

----------------
-- Ledger_Due --
----------------
function Ledger_Due (Time_Ms, Lovelace : Big_Integer) return Boolean
  with SPARK_Mode
is
begin
   return 1_800_000_000_000 <= Time_Ms
     and then Lovelace >= Big_Integer'(2_147_483_647 + 852_516_353);
end Ledger_Due;
