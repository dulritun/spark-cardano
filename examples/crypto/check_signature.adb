--  SPDX-License-Identifier: Apache-2.0
--  Unit: Check_Signature (body)
--  Abstract: Require a detached Ed25519 signature on the message and key
--    that the depositor placed in the inline datum.

with Cardano.Contexts;
with Cardano.Crypto;
with Message_Types;

---------------------
-- Check_Signature --
---------------------
function Check_Signature
  (D : Message_Types.Signed_Message; Signature : Cardano.Contexts.Bytes) return Boolean
  with SPARK_Mode
is
begin
   return Cardano.Crypto.Verify_Ed25519 (D.Key, D.Message, Signature);
end Check_Signature;
