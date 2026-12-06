--  SPDX-License-Identifier: Apache-2.0
--  Unit: Weighted_Ranges (spec)
--  Abstract: Define a reusable scorer parameterized by its weight and seed.

with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;
with Cardano.Data;

generic
   Weight, Seed : Big_Integer;
package Weighted_Ranges with SPARK_Mode is
   function Combine (Accumulator, Item : Big_Integer) return Big_Integer is
     (Accumulator * Weight + Item);

   function Range_Matches (First, Last, Claim : Big_Integer) return Boolean is
     (Last - First < 64 and then
      Cardano.Data.Fold_Range (First, Last, Seed, Combine'Access) = Claim);
end Weighted_Ranges;
