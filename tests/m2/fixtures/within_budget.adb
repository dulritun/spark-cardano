function Within_Budget (Quantity, Unit_Price : Integer) return Boolean with SPARK_Mode is
begin
   return Quantity >= 0 and then Unit_Price >= 0 and then Quantity * Unit_Price <= 100;
end Within_Budget;
