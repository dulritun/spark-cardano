--  SPDX-License-Identifier: Apache-2.0
--  Unit: Unequal (body)
--  Abstract: Compares a Boolean flag for inequality with a numeric comparison.

function Unequal (Gate : Boolean; Value : Integer) return Boolean with SPARK_Mode is
begin
   return Gate /= (Value - 1 < Value);
end Unequal;
