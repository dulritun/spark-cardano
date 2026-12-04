--  SPDX-License-Identifier: Apache-2.0
--  Unit: Lazy_Predicate (body)
--  Abstract: Tests short-circuiting around an overflow-prone comparison.

function Lazy_Predicate (Use_And : Boolean; Gate : Boolean; Value : Integer)
  return Boolean with SPARK_Mode is
begin
   if Use_And then
      return Gate and then Value + 1 > Value;
   else
      return Gate or else Value + 1 > Value;
   end if;
end Lazy_Predicate;
