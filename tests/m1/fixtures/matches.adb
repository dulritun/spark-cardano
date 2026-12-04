--  SPDX-License-Identifier: Apache-2.0
--  Unit: Matches (body)
--  Abstract: Compares a negated Boolean flag with an integer comparison.

function Matches (Invert : Boolean; Left : Integer; Right : Integer)
  return Boolean with SPARK_Mode is
begin
   return (not Invert) = (Left + 1 <= Right);
end Matches;
