--  SPDX-License-Identifier: Apache-2.0
--  Unit: Add_Dozen (body)
--  Abstract: Adds twelve using mixed-case references to the input parameter.

function Add_Dozen (Count : in Integer) return Integer with SPARK_Mode is
begin
   -- Ignore this different spelling in the comment: Count + 1.
   return count + 12;
end;
