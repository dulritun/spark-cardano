--  SPDX-License-Identifier: Apache-2.0
--  Unit: Score_Range (body)
--  Abstract: Check the ordered score of an inclusive interval supplied in a
--    two-element list, processing at most 64 integers in one script invocation.

with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;
with Cardano.Data;
with Quantity_Rules;

-----------------
-- Score_Range --
-----------------
function Score_Range (Datum, Redeemer : Cardano.Data.Value) return Boolean
  with SPARK_Mode
is
begin
   if Cardano.Data.Kind (Datum) = 2 and then Cardano.Data.Count (Datum) = 2 then
      return Quantity_Rules.Range_Matches
        (Cardano.Data.As_Integer (Cardano.Data.Element (Datum, 0)),
         Cardano.Data.As_Integer (Cardano.Data.Element (Datum, 1)),
         Cardano.Data.As_Integer (Redeemer));
   else
      return False;
   end if;
end Score_Range;
