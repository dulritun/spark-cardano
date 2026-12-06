--  SPDX-License-Identifier: Apache-2.0
--  Unit: Claim_Change (body)
--  Abstract: Accept a positive pending quantity only when the outer state
--    is active and the redeemer equals the quantity in its inner variant.

with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;
with Transition_Terms;

------------------
-- Claim_Change --
------------------
function Claim_Change (Datum : Transition_Terms.State; Redeemer : Big_Integer)
  return Boolean with SPARK_Mode
is
begin
   case Datum.Active is
      when False =>
         return False;
      when True =>
         case Datum.Change.Present is
            when False =>
               return False;
            when True =>
               return Datum.Change.Quantity > 0 and then Datum.Change.Quantity = Redeemer;
         end case;
   end case;
end Claim_Change;
