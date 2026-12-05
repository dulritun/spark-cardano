--  SPDX-License-Identifier: Apache-2.0
--  Unit: Escrow_Data_Matches (body)
--  Abstract: Checks declared escrow data and selects terms for the requested action.

with Escrow_Data_Types;
use Escrow_Data_Types;

-------------------------
-- Escrow_Data_Matches --
-------------------------
function Escrow_Data_Matches (D : Escrow_Datum; Action : Escrow_Action)
  return Boolean
  with SPARK_Mode
is
begin
   return D.Buyer /= D.Seller and then Is_Positive (D.Deadline)
     and then D.Terms.Kind = Action
     and then (case Action is
                  when Release => D.Terms.Minimum.Present
                    and then Is_Positive (D.Terms.Minimum.Value),
                  when Refund => True);
end Escrow_Data_Matches;
