--  SPDX-License-Identifier: Apache-2.0
--  Unit: Sum_Quantities (body)
--  Abstract: Accept a spend when its integer redeemer equals the sum of the
--    signed asset quantities supplied in its list datum.

with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;
with Cardano.Data;

--------------------
-- Sum_Quantities --
--------------------
function Sum_Quantities (Datum, Redeemer : Cardano.Data.Value) return Boolean
  with SPARK_Mode
is
begin
   return Cardano.Data.Sum_Integers (Datum) = Cardano.Data.As_Integer (Redeemer);
end Sum_Quantities;
