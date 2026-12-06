--  SPDX-License-Identifier: Apache-2.0
--  Unit: Quantity_Rules (spec)
--  Abstract: Defines an order-sensitive rule for combining a running value
--    with the next signed quantity in a list.

with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;

with Cardano.Data;

package Quantity_Rules with SPARK_Mode is
   function Combine (Accumulator, Item : Big_Integer) return Big_Integer is
     (Accumulator * 3 + Item);
   function Range_Matches (First, Last, Claim : Big_Integer) return Boolean is
     (Last - First < 64 and then
      Cardano.Data.Fold_Range (First, Last, 2, Combine'Access) = Claim);
end Quantity_Rules;
