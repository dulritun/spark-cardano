--  SPDX-License-Identifier: Apache-2.0
--  Unit: Minimum_Input (body)
--  Abstract: Approves a spend when its own script output holds at least
--    five ada and both the datum and redeemer are zero.

with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;
with Cardano.Contexts;
with Cardano.Transactions;

-------------------
-- Minimum_Input --
-------------------
function Minimum_Input
  (Datum, Redeemer : Integer; Ctx : Cardano.Contexts.Spending_Context)
   return Boolean with SPARK_Mode
is
   Input : constant Cardano.Transactions.Transaction_Input :=
     Cardano.Transactions.Input_At (Ctx, Cardano.Transactions.Own_Reference (Ctx));
begin
   return Datum = 0 and then Redeemer = 0
     and then Input.Resolved.Address.Is_Script
     and then Input.Resolved.Lovelace >= 5_000_000;
end Minimum_Input;
