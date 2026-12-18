--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.LMS (spec)
--  Abstract: Generate the fixed RFC 8554 profile for Plutus V3 at protocol 11.

package Compiler.LMS is
   --  Three byte strings in key, message, signature order. Returns q or -1.
   function Verifier return String;
end Compiler.LMS;
