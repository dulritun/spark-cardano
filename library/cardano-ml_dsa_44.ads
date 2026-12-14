--  SPDX-License-Identifier: Apache-2.0
--  Unit: Cardano.ML_DSA_44 (spec)
--  Abstract: Verifies detached pure ML-DSA-44 signatures with an empty context.

with Cardano.Contexts;

package Cardano.ML_DSA_44 with SPARK_Mode is
   subtype Bytes is Contexts.Bytes;
   Public_Key_Size : constant := 1_312;
   Signature_Size  : constant := 2_420;

   --  Structural checks only. Success does not authenticate a message.
   function Encoding_Valid (Key, Signature : Bytes) return Boolean
     with Global => null;

   --  Native pure ML-DSA-44 verification with an empty context.
   function Verify_ML_DSA_44 (Key, Message, Signature : Bytes) return Boolean
     with Global => null;
end Cardano.ML_DSA_44;
