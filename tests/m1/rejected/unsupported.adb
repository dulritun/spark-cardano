function Unsupported (Value : Integer) return Integer with SPARK_Mode is
begin
   return Value / 2;
end Unsupported;
