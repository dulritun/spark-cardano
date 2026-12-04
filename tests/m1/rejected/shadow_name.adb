--  SPDX-License-Identifier: Apache-2.0
--  Unit: Shadow_Name (body)
--  Abstract: Exercises rejection of a local constant that shadows True.

function Shadow_Name return Boolean with SPARK_Mode is
   True : constant Boolean := False;
begin
   return True;
end Shadow_Name;
