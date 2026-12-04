--  SPDX-License-Identifier: Apache-2.0
--  Unit: Product (body)
--  Abstract: Computes the checked product of a quantity and a unit price.

function Product (Quantity, Unit_Price : Integer) return Integer with SPARK_Mode is
begin
   return Quantity * Unit_Price;
end Product;
