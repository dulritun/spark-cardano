function Illegal (Value : Integer) return Integer with SPARK_Mode is
begin
   return Missing + Value;
end Illegal;
