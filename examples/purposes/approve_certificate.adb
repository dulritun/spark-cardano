--  SPDX-License-Identifier: Apache-2.0
--  Unit: Approve_Certificate (body)
--  Abstract: Require the configured issuer to approve this certifying operation.

with Cardano.Contexts;

-------------------------
-- Approve_Certificate --
-------------------------
function Approve_Certificate
  (Issuer : Cardano.Contexts.Key_Hash; Action : Integer;
   Ctx : Cardano.Contexts.Certifying_Context) return Boolean
  with SPARK_Mode
is
begin
   return Cardano.Contexts.Signed_By (Ctx, Issuer)
     and then Action = 0
     and then Cardano.Contexts.Certificate_Is (Ctx, 1);
end Approve_Certificate;
