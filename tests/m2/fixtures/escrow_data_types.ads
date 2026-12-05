--  SPDX-License-Identifier: Apache-2.0
--  Unit: Escrow_Data_Types (spec)
--  Abstract: Defines the key hashes, action terms and deadline of an example escrow datum.

with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;
with Interfaces;

package Escrow_Data_Types with SPARK_Mode is
   type Bytes is array (Positive range <>) of Interfaces.Unsigned_8;
   subtype Key_Hash is Bytes (1 .. 28);
   type Escrow_Action is (Release, Refund);

   type Maybe_Amount (Present : Boolean := False) is record
      case Present is
         when False => null;
         when True  => Value : Big_Integer;
      end case;
   end record;

   type Action_Terms (Kind : Escrow_Action := Refund) is record
      case Kind is
         when Release => Minimum : Maybe_Amount;
         when Refund  => null;
      end case;
   end record;

   type Escrow_Datum is record
      Buyer, Seller : Key_Hash;
      Deadline      : Big_Integer;
      Terms         : Action_Terms;
   end record;

   function Is_Positive (X : Big_Integer) return Boolean is (X > 0);
end Escrow_Data_Types;
