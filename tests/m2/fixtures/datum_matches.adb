function Datum_Matches (Datum, Redeemer : Integer) return Boolean with SPARK_Mode is
begin
   return Datum = Redeemer;
end Datum_Matches;
