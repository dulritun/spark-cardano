--  SPDX-License-Identifier: Apache-2.0
--  Unit: Product_Literal (body)
--  Abstract: Tests rejection of a product with an out-of-range positive literal.

function Product_Literal return Integer with SPARK_Mode is
begin
   return -2_147_483_648 * 1;
end Product_Literal;
