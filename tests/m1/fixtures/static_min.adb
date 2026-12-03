function Static_Min return Integer with SPARK_Mode is
   Lower_Bound : constant Integer := -2_147_483_648;
   First_Value : constant Integer := Lower_Bound + (+0);
begin
   return First_Value;
end Static_Min;
