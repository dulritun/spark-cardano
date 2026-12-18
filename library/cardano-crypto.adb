--  SPDX-License-Identifier: Apache-2.0
--  Unit: Cardano.Crypto (body)
--  Abstract: Uses libsodium for hashes and Ed25519, and delegates native
--    LMS and ML-DSA-44 verification to their SPARK implementations.

with Interfaces.C;
with System;
with Cardano.LMS;
with Cardano.ML_DSA_44;

package body Cardano.Crypto with SPARK_Mode => Off is
   pragma Linker_Options ("-lsodium");
   package C renames Interfaces.C;
   use type C.int;

   function Init return C.int with Import, Convention => C, External_Name => "sodium_init";
   function SHA256 (Output, Input : System.Address; Size : C.unsigned_long_long) return C.int
     with Import, Convention => C, External_Name => "crypto_hash_sha256";
   function Blake (Output : System.Address; Width : C.size_t; Input : System.Address;
                   Size : C.unsigned_long_long; Key : System.Address; Key_Size : C.size_t) return C.int
     with Import, Convention => C, External_Name => "crypto_generichash_blake2b";
   function Verify (Signature, Message : System.Address; Size : C.unsigned_long_long;
                    Key : System.Address) return C.int
     with Import, Convention => C, External_Name => "crypto_sign_verify_detached";

   --------------
   -- SHA2_256 --
   --------------
   function SHA2_256 (Message : Bytes) return Digest_256 is
   begin
      return Digest : Digest_256 do
         if SHA256 (Digest'Address, Message'Address, C.unsigned_long_long (Message'Length)) /= 0 then
            raise Program_Error with "libsodium SHA-256 failed";
         end if;
      end return;
   end SHA2_256;

   ------------------
   -- Blake2b_Hash --
   ------------------
   function Blake2b_Hash (Message : Bytes; Width : Positive) return Bytes is
   begin
      return Digest : Bytes (1 .. Width) do
         if Blake (Digest'Address, C.size_t (Width), Message'Address, C.unsigned_long_long (Message'Length),
                   System.Null_Address, 0) /= 0
         then
            raise Program_Error with "libsodium BLAKE2b failed";
         end if;
      end return;
   end Blake2b_Hash;

   -----------------
   -- Blake2b_224 --
   -----------------
   function Blake2b_224 (Message : Bytes) return Digest_224 is (Blake2b_Hash (Message, 28));

   -----------------
   -- Blake2b_256 --
   -----------------
   function Blake2b_256 (Message : Bytes) return Digest_256 is (Blake2b_Hash (Message, 32));

   --------------------
   -- Verify_Ed25519 --
   --------------------
   function Verify_Ed25519 (Key, Message, Signature : Bytes) return Boolean is
     (Key'Length = 32 and then Signature'Length = 64 and then
      Verify (Signature'Address, Message'Address, C.unsigned_long_long (Message'Length), Key'Address) = 0);

   ----------------
   -- Verify_LMS --
   ----------------
   function Verify_LMS (Key, Message, Signature : Bytes) return Integer is
     (Cardano.LMS.Verify_LMS (Key, Message, Signature));

   ----------------------
   -- Verify_ML_DSA_44 --
   ----------------------
   function Verify_ML_DSA_44 (Key, Message, Signature : Bytes) return Boolean is
     (Cardano.ML_DSA_44.Verify_ML_DSA_44 (Key, Message, Signature));
begin
   if Init < 0 then
      raise Program_Error with "libsodium initialization failed";
   end if;
end Cardano.Crypto;
