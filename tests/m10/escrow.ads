--  SPDX-License-Identifier: Apache-2.0
--  Unit: Escrow (spec)
--  Abstract: States the authorization and settlement conditions for both
--    actions of the deployed Ada escrow for formal verification.

with Ada.Numerics.Big_Numbers.Big_Integers;
with Cardano.Contexts;
with Escrow_Types;
use Ada.Numerics.Big_Numbers.Big_Integers;
use Cardano.Contexts;
use Escrow_Types;

function Escrow
  (D : Escrow_Datum; Action : Escrow_Action;
   Ctx : Spending_Context) return Boolean
  with SPARK_Mode, Global => null,
       Contract_Cases =>
         (Action = Release =>
            Escrow'Result =
              (Signed_By (Ctx, D.Buyer) and Pays_Own_Value_To (Ctx, D.Seller)
               and Before_Deadline (Ctx, D.Deadline)
               and D.Deadline > 0 and D.Buyer /= D.Seller),
          Action = Refund =>
            Escrow'Result =
              (Signed_By (Ctx, D.Buyer) and Pays_Own_Value_To (Ctx, D.Buyer)
               and At_Or_After (Ctx, D.Deadline)
               and D.Deadline > 0 and D.Buyer /= D.Seller));
