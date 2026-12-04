--  SPDX-License-Identifier: Apache-2.0
--  Unit: Mixed_Record_Matches (body)
--  Abstract: Matches a ledger amount while leaving the bounded count unused.

with Ada.Numerics.Big_Numbers.Big_Integers; use Ada.Numerics.Big_Numbers.Big_Integers;
with Mixed_Record_Types;

--------------------------
-- Mixed_Record_Matches --
--------------------------
function Mixed_Record_Matches
  (Datum : Mixed_Record_Types.Counted_Amount; Redeemer : Big_Integer) return Boolean
  with SPARK_Mode
is
begin
   return Datum.Amount = Redeemer;
end Mixed_Record_Matches;
