--  SPDX-License-Identifier: Apache-2.0
--  Unit: Static_Product (body)
--  Abstract: Tests rejection of a product that overflows before scaling by 0.

function Static_Product return Integer with SPARK_Mode is
begin
   return 65_536 * 65_536 * 0;
end Static_Product;
