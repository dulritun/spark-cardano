--  SPDX-License-Identifier: Apache-2.0
--  Unit: Approve_Proposal (body)
--  Abstract: Require the configured issuer to approve this proposing operation.

with Cardano.Contexts;

----------------------
-- Approve_Proposal --
----------------------
function Approve_Proposal
  (Issuer : Cardano.Contexts.Key_Hash; Action : Integer;
   Ctx : Cardano.Contexts.Proposing_Context) return Boolean
  with SPARK_Mode
is
begin
   return Cardano.Contexts.Signed_By (Ctx, Issuer)
     and then Action = 0
     and then Cardano.Contexts.Proposal_Is (Ctx, 0);
end Approve_Proposal;
