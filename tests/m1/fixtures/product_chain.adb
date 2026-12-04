--  SPDX-License-Identifier: Apache-2.0
--  Unit: Product_Chain (body)
--  Abstract: Exercises intermediate overflow across chained multiplications.

function Product_Chain (Left, Middle, Right : Integer) return Integer with SPARK_Mode is
begin
   return Left * Middle * Right;
end Product_Chain;
