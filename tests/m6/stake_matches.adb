--  SPDX-License-Identifier: Apache-2.0
--  Unit: Stake_Matches (body)
--  Abstract: Test the first output for a named staking key (0), staking
--    script (1), pointer (2) or absent staking reference (3).

with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;
with Cardano.Contexts;
use type Cardano.Contexts.Bytes;
with Cardano.Transactions;

-------------------
-- Stake_Matches --
-------------------
function Stake_Matches
  (Datum : Cardano.Contexts.Key_Hash; Redeemer : Integer;
   Ctx : Cardano.Contexts.Spending_Context) return Boolean with SPARK_Mode
is
   Address : constant Cardano.Transactions.Payment_Address :=
     Cardano.Transactions.Output_At (Ctx, 0).Address;
begin
   return (Address.Has_Stake_Credential and then Address.Stake_Hash = Datum
           and then ((Address.Stake_Is_Script and then Redeemer = 1)
                     or else (not Address.Stake_Is_Script and then Redeemer = 0)))
     or else (Address.Stake_Is_Pointer and then Redeemer = 2
              and then Address.Stake_Slot = 1
              and then Address.Stake_Transaction_Index = 0
              and then Address.Stake_Certificate_Index = 2)
     or else (not Address.Has_Stake_Reference and then Redeemer = 3);
end Stake_Matches;
