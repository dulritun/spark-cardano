--  SPDX-License-Identifier: Apache-2.0
--  Unit: Cardano.LMS (spec)
--  Abstract: Verifies RFC 8554 single-level HSS signatures with
--    LMS_SHA256_M32_H10 and LMOTS_SHA256_N32_W4.

with Cardano.Contexts;

package Cardano.LMS with SPARK_Mode is
   subtype Bytes is Contexts.Bytes;
   Public_Key_Size : constant := 60;
   Signature_Size  : constant := 2_512;

   --  The result is the authenticated leaf number or -1 on rejection.
   function Verify_LMS (Key, Message, Signature : Bytes) return Integer
     with Global => null,
          Post => Verify_LMS'Result in -1 .. 1_023;
end Cardano.LMS;
