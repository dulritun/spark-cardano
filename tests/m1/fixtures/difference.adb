function Difference (Left : Integer; Right : Integer) return Integer with SPARK_Mode is
   Delta_Value : constant Integer := Left - Right;
begin
   return Delta_Value;
end Difference;
