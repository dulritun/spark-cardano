--  SPDX-License-Identifier: Apache-2.0
--  Unit: Unsupported_Mod (body)
--  Abstract: Exercise rejection of modulus, which differs from signed remainder.

with Ada.Numerics.Big_Numbers.Big_Integers; use Ada.Numerics.Big_Numbers.Big_Integers;

---------------------
-- Unsupported_Mod --
---------------------
function Unsupported_Mod (Left, Right : Big_Integer) return Big_Integer
  with SPARK_Mode
is
begin
   return Left mod Right;
end Unsupported_Mod;
