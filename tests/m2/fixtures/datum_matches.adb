--  SPDX-License-Identifier: Apache-2.0
--  Unit: Datum_Matches (body)
--  Abstract: Accepts a spend when its integer datum equals its redeemer.

function Datum_Matches (Datum, Redeemer : Integer) return Boolean with SPARK_Mode is
begin
   return Datum = Redeemer;
end Datum_Matches;
