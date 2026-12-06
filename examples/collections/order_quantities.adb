--  SPDX-License-Identifier: Apache-2.0
--  Unit: Order_Quantities (body)
--  Abstract: Compare the claimed result with an ordered left fold of the
--    list datum using the project's quantity rule and a seed of two.

with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;
with Cardano.Data;
with Quantity_Rules;

----------------------
-- Order_Quantities --
----------------------
function Order_Quantities (Datum, Redeemer : Cardano.Data.Value) return Boolean
  with SPARK_Mode
is
begin
   return Cardano.Data.Fold_Integers (Datum, 2, Quantity_Rules.Combine'Access)
     = Cardano.Data.As_Integer (Redeemer);
end Order_Quantities;
