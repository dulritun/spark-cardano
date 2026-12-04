--  SPDX-License-Identifier: Apache-2.0
--  Unit: Named_Static (body)
--  Abstract: Exercises rejection of static overflow through a named constant.

function Named_Static return Integer with SPARK_Mode is
   High : constant Integer := 2_147_483_647;
begin
   return (High + 1) - 1;
end Named_Static;
