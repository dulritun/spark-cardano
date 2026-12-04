--  SPDX-License-Identifier: Apache-2.0
--  Unit: Credit_Limit (body)
--  Abstract: Adds the largest signed 32-bit integer to the input.

function Credit_Limit (Amount : Integer) return Integer is
begin
   return AMOUNT + 2_147_483_647;
end Credit_Limit;
