--  SPDX-License-Identifier: Apache-2.0
--  Unit: Approve_Multiple (body)
--  Abstract: Require the configured issuer to approve this multi operation.

with Cardano.Contexts;

----------------------
-- Approve_Multiple --
----------------------
function Approve_Multiple
  (Issuer : Cardano.Contexts.Key_Hash; Action : Integer;
   Ctx : Cardano.Contexts.Multi_Context) return Boolean
  with SPARK_Mode
is
begin
   return Cardano.Contexts.Signed_By (Ctx, Issuer)
     and then Cardano.Contexts.Purpose_Is (Ctx, Action);
end Approve_Multiple;
