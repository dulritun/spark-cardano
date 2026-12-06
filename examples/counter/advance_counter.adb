--  SPDX-License-Identifier: Apache-2.0
--  Unit: Advance_Counter (body)
--  Abstract: Preserve the locked value across three public increments,
--    then permit anyone to close the counter at its terminal state.

with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;
with Cardano.Contexts;

---------------------
-- Advance_Counter --
---------------------
function Advance_Counter
  (D, Action : Big_Integer; Ctx : Cardano.Contexts.Spending_Context) return Boolean
  with SPARK_Mode
is
begin
   return (D >= 0 and then D < 3 and then Action = D + 1
           and then Cardano.Contexts.Continues_With (Ctx, Action))
     or else (D = 3 and then Action = 0);
end Advance_Counter;
