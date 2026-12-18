--  SPDX-License-Identifier: Apache-2.0
--  Unit: HSS_Verify (body)
--  Abstract: Verify a single HSS layer and return its leaf index or -1.

with Cardano.Data;
with Cardano.Crypto;

----------------
-- HSS_Verify --
----------------
function HSS_Verify (Key, Message, Signature : Cardano.Data.Value) return Integer
  with SPARK_Mode
is
begin
   return Cardano.Crypto.Verify_LMS
     (Cardano.Data.As_Bytes (Key), Cardano.Data.As_Bytes (Message),
      Cardano.Data.As_Bytes (Signature));
end HSS_Verify;
