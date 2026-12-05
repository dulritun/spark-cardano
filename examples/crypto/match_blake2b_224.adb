--  SPDX-License-Identifier: Apache-2.0
--  Unit: Match_Blake2b_224 (body)
--  Abstract: Check the redeemer bytes against the digest committed in the datum.

with Cardano.Contexts; use type Cardano.Contexts.Bytes;
with Cardano.Crypto;

-----------------------
-- Match_Blake2b_224 --
-----------------------
function Match_Blake2b_224 (Expected, Message : Cardano.Contexts.Bytes) return Boolean
  with SPARK_Mode
is
begin
   return Expected = Cardano.Crypto.Blake2b_224 (Message);
end Match_Blake2b_224;
