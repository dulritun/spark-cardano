--  SPDX-License-Identifier: Apache-2.0
--  Unit: Enterprise_Payout (body)
--  Abstract: Require an output paying at least five ADA to the named payment
--    key with no staking reference.

with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;
with Cardano.Contexts;
use type Cardano.Contexts.Bytes;
with Cardano.Transactions;

-----------------------
-- Enterprise_Payout --
-----------------------
function Enterprise_Payout
  (Datum : Cardano.Contexts.Key_Hash; Redeemer : Integer;
   Ctx : Cardano.Contexts.Spending_Context) return Boolean with SPARK_Mode
is
   Payout : constant Cardano.Transactions.Transaction_Output :=
     Cardano.Transactions.Output_At (Ctx, Redeemer);
begin
   return not Payout.Address.Has_Stake_Reference
     and then not Payout.Address.Is_Script
     and then Payout.Address.Payment_Hash = Datum
     and then Payout.Lovelace >= 5_000_000;
end Enterprise_Payout;
