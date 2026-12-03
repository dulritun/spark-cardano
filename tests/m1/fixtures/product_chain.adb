function Product_Chain (Left, Middle, Right : Integer) return Integer with SPARK_Mode is
begin
   return Left * Middle * Right;
end Product_Chain;
