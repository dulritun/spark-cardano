--  SPDX-License-Identifier: Apache-2.0
--  Unit: Approve_Withdrawal (body)
--  Abstract: Require the configured issuer to approve this rewarding operation.

with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;
with Cardano.Contexts;

------------------------
-- Approve_Withdrawal --
------------------------
function Approve_Withdrawal
  (Issuer : Cardano.Contexts.Key_Hash; Action : Integer;
   Ctx : Cardano.Contexts.Rewarding_Context) return Boolean
  with SPARK_Mode
is
begin
   return Cardano.Contexts.Signed_By (Ctx, Issuer)
     and then Action = 0
     and then Cardano.Contexts.Withdraws_Exactly (Ctx, 0);
end Approve_Withdrawal;
