--  SPDX-License-Identifier: Apache-2.0
--  Unit: Product_Expression (body)
--  Abstract: Tests operator precedence and signed bounds in products.

function Product_Expression (Choice, Value, Factor : Integer) return Integer with SPARK_Mode is
   Base : constant Integer := 2 * 3;
begin
   if Choice = 0 then
      return Base + Value * Factor - 1;
   else
      if Choice = 1 then
         return -Value * Factor;
      else
         if Choice = 2 then
            return -1_073_741_824 * Factor;
         else
            if Choice = 3 then
               return (-2_147_483_648) * Factor;
            else
               return Base;
            end if;
         end if;
      end if;
   end if;
end Product_Expression;
