--  SPDX-License-Identifier: Apache-2.0
--  Unit: Verify (body)
--  Abstract: Expose the ML-DSA-44 operation for differential tests.

with Cardano.Crypto;
with Cardano.Contexts;

------------
-- Verify --
------------
function Verify (Key, Message, Signature : Cardano.Contexts.Bytes) return Boolean
  with SPARK_Mode
is
begin
   return Cardano.Crypto.Verify_ML_DSA_44 (Key, Message, Signature);
end Verify;
