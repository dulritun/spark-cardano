--  SPDX-License-Identifier: Apache-2.0
--  Unit: Static_Intermediate (body)
--  Abstract: Tests rejection of a sum that overflows before subtraction.

function Static_Intermediate (Value : Integer) return Integer with SPARK_Mode is
begin
   return (2147483647 + 1) - 1;
end Static_Intermediate;
