--  SPDX-License-Identifier: Apache-2.0
--  Unit: Message_Types (spec)
--  Abstract: Stores a public Ed25519 verification key and a 64-byte message
--    in a script output's inline datum.

with Cardano.Contexts;

package Message_Types with SPARK_Mode is
   subtype Bytes_32 is Cardano.Contexts.Bytes (1 .. 32);
   subtype Bytes_64 is Cardano.Contexts.Bytes (1 .. 64);
   type Signed_Message is record
      Key : Bytes_32;
      Message : Bytes_64;
   end record;
end Message_Types;
