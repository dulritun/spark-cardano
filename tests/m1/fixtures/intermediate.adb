function Intermediate (Value : Integer) return Integer with SPARK_Mode is
begin
   return (Value + 1) - 1;
end Intermediate;
