--  SPDX-License-Identifier: Apache-2.0
--  Unit: One_Shot (body)
--  Abstract: Authorizes one unit of the named asset when the transaction
--    consumes the exact output selected at deployment.

with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;
with Cardano.Contexts;
with Cardano.Transactions;

--------------
-- One_Shot --
--------------
function One_Shot
  (Seed   : Cardano.Transactions.Output_Reference;
   Token  : Cardano.Contexts.Bytes;
   Action : Integer;
   Ctx    : Cardano.Contexts.Minting_Context) return Boolean
  with SPARK_Mode
is
begin
   return Action = 0
     and then Cardano.Transactions.Consumes (Ctx, Seed)
     and then Cardano.Contexts.Mints_Exactly (Ctx, Token, 1);
end One_Shot;
