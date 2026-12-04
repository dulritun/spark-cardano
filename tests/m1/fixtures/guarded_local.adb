--  SPDX-License-Identifier: Apache-2.0
--  Unit: Guarded_Local (body)
--  Abstract: Chains local constants and conditionally adds two to the result.

function Guarded_Local (V0, N : in Integer; Add_Two : Boolean)
   return Integer with SPARK_Mode is
   First_Value : constant Integer := V0 - N;
   Base_Value : constant Integer := First_Value + 0;
begin
   if Add_Two then
      return Base_Value + 2;
   else
      return Base_Value;
   end if;
end Guarded_Local;
