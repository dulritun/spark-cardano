--  SPDX-License-Identifier: Apache-2.0
--  Unit: Escrow (body)
--  Abstract: Releases the full deposit to the seller before the deadline or
--    refunds the buyer thereafter. Either action requires the buyer to sign.

with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;
with Cardano.Contexts;
use type Cardano.Contexts.Bytes;
with Escrow_Types;
use Escrow_Types;

------------
-- Escrow --
------------
function Escrow
  (D : Escrow_Datum; Action : Escrow_Action;
   Ctx : Cardano.Contexts.Spending_Context) return Boolean
  with SPARK_Mode
is
begin
   return D.Buyer /= D.Seller and then D.Deadline > 0
     and then Cardano.Contexts.Signed_By (Ctx, D.Buyer)
     and then (case Action is
                 when Release =>
                   Cardano.Contexts.Before_Deadline (Ctx, D.Deadline)
                   and then Cardano.Contexts.Pays_Own_Value_To (Ctx, D.Seller),
                 when Refund =>
                   Cardano.Contexts.At_Or_After (Ctx, D.Deadline)
                   and then Cardano.Contexts.Pays_Own_Value_To (Ctx, D.Buyer));
end Escrow;
