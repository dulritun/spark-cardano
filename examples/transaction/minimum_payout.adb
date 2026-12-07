--  SPDX-License-Identifier: Apache-2.0
--  Unit: Minimum_Payout (body)
--  Abstract: Checks that the output selected by the redeemer pays at least
--    five ada to the payment key identified by the inline datum.

with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;
with Cardano.Contexts;
use type Cardano.Contexts.Bytes;
with Cardano.Transactions;

--------------------
-- Minimum_Payout --
--------------------
function Minimum_Payout
  (Datum : Cardano.Contexts.Key_Hash; Redeemer : Integer;
   Ctx : Cardano.Contexts.Spending_Context) return Boolean with SPARK_Mode
is
   Payout : constant Cardano.Transactions.Transaction_Output :=
     Cardano.Transactions.Output_At (Ctx, Redeemer);
begin
   return not Payout.Address.Is_Script
     and then Payout.Address.Payment_Hash = Datum
     and then Payout.Lovelace >= 5_000_000;
end Minimum_Payout;
