function Product (Quantity, Unit_Price : Integer) return Integer with SPARK_Mode is
begin
   return Quantity * Unit_Price;
end Product;
