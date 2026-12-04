--  SPDX-License-Identifier: Apache-2.0
--  Unit: Payment_Matches (body)
--  Abstract: Compares the requested amount and the deadline encoded in the datum.

with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;
with Payment_Types;

---------------------
-- Payment_Matches --
---------------------
function Payment_Matches
  (Datum : Payment_Types.Payment_Terms; Requested_Lovelace : Big_Integer)
   return Boolean
  with SPARK_Mode
is
begin
   return Datum.Amount_Lovelace = Requested_Lovelace
     and then Datum.Deadline_Ms >= 1_800_000_000_000;
end Payment_Matches;
