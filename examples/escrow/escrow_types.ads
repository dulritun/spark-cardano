--  SPDX-License-Identifier: Apache-2.0
--  Unit: Escrow_Types (spec)
--  Abstract: Defines the buyer, seller, POSIX deadline and spending actions
--    of a buyer-authorized escrow.

with Cardano.Contexts;

package Escrow_Types with SPARK_Mode is
   type Escrow_Action is (Release, Refund);
   type Escrow_Datum is record
      Buyer, Seller : Cardano.Contexts.Key_Hash;
      Deadline      : Cardano.Contexts.POSIX_Time;
   end record;
end Escrow_Types;
