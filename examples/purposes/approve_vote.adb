--  SPDX-License-Identifier: Apache-2.0
--  Unit: Approve_Vote (body)
--  Abstract: Require the configured issuer to approve this voting operation.

with Cardano.Contexts;

------------------
-- Approve_Vote --
------------------
function Approve_Vote
  (Issuer : Cardano.Contexts.Key_Hash; Action : Integer;
   Ctx : Cardano.Contexts.Voting_Context) return Boolean
  with SPARK_Mode
is
begin
   return Cardano.Contexts.Signed_By (Ctx, Issuer)
     and then Action = 0
     and then Cardano.Contexts.Voter_Is (Ctx, 1);
end Approve_Vote;
