--  SPDX-License-Identifier: Apache-2.0
--  Unit: Native_Only (body)
--  Abstract: Confirm the compiler rejects native ML-DSA-44 at the call site.

with Cardano.Crypto;
with Cardano.Contexts;

-----------------
-- Native_Only --
-----------------
function Native_Only (Key, Signature : Cardano.Contexts.Bytes) return Boolean
  with SPARK_Mode
is
begin
   return Cardano.Crypto.Verify_ML_DSA_44 (Key, Key, Signature);
end Native_Only;
