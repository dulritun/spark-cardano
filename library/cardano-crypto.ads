--  SPDX-License-Identifier: Apache-2.0
--  Unit: Cardano.Crypto (spec)
--  Abstract: Exposes byte-string hashes and detached signature verification to
--    Ada policies. Digest lengths are measured in bytes.

with Cardano.Contexts;

package Cardano.Crypto with SPARK_Mode is
   subtype Bytes is Contexts.Bytes;
   subtype Digest_224 is Bytes (1 .. 28);
   subtype Digest_256 is Bytes (1 .. 32);

   function SHA2_256 (Message : Bytes) return Digest_256 with Global => null;
   function Blake2b_224 (Message : Bytes) return Digest_224 with Global => null;
   function Blake2b_256 (Message : Bytes) return Digest_256 with Global => null;
   --  Invalid key or signature lengths yield False. Inputs are the 32-byte
   --  public key, raw message and 64-byte detached signature in that order.
   function Verify_Ed25519 (Key, Message, Signature : Bytes) return Boolean with Global => null;

   --  RFC 8554 HSS with one LMS_SHA256_M32_H10 tree and LMOTS_SHA256_N32_W4.
   --  Return the authenticated leaf index (0 .. 1023), or -1 on rejection.
   function Verify_LMS (Key, Message, Signature : Bytes) return Integer
     with Global => null;

   --  Native pure ML-DSA-44 verification with an empty context.
   function Verify_ML_DSA_44 (Key, Message, Signature : Bytes) return Boolean
     with Global => null;
end Cardano.Crypto;
