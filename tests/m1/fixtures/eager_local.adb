function Eager_Local (Value : Integer) return Integer with SPARK_Mode is
   Unused : constant Integer := Value + 1;
begin
   return Value;
end Eager_Local;
