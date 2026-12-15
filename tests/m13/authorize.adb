--  SPDX-License-Identifier: Apache-2.0
--  Unit: Authorize (body)
--  Abstract: Require both signatures on the same Hydra release message.

with Cardano.Crypto;
with Cardano.Contexts;

---------------
-- Authorize --
---------------
function Authorize
  (Signer, Public_Key, Message, Classical, Quantum : Cardano.Contexts.Bytes)
   return Boolean with SPARK_Mode
is
begin
   return Cardano.Crypto.Verify_Ed25519 (Signer, Message, Classical)
     and then Cardano.Crypto.Verify_ML_DSA_44 (Public_Key, Message, Quantum);
end Authorize;
