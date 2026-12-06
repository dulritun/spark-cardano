--  SPDX-License-Identifier: Apache-2.0
--  Unit: Quantity_Rules (spec)
--  Abstract: Defines an order-sensitive rule for combining a running value
--    with the next signed quantity in a list.

with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;

package Quantity_Rules with SPARK_Mode is
   function Combine (Accumulator, Item : Big_Integer) return Big_Integer is
     (Accumulator * 3 + Item);
end Quantity_Rules;
