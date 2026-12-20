--  SPDX-License-Identifier: Apache-2.0
--  Unit: Configured_Policy (body)
--  Abstract: Exercise record and integer deployment arguments on a test policy.

with Deployment_Types;
with Cardano.Contexts;

-----------------------
-- Configured_Policy --
-----------------------
function Configured_Policy
  (Bounds : Deployment_Types.Limits; Excluded : Integer;
   Action : Integer; Ctx : Cardano.Contexts.Minting_Context) return Boolean
  with SPARK_Mode
is
begin
   return Action >= Bounds.Minimum and then Action <= Bounds.Maximum
     and then Action /= Excluded;
end Configured_Policy;
