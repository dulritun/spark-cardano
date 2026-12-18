--  SPDX-License-Identifier: Apache-2.0
--  Unit: M2_Spending (spec)
--  Abstract: Declares Plutus V3 spending script generation for predicates
--    over integer data, byte strings, and composite datums.

with Compiler.IR;

package M2_Spending is
   --  P has passed Compiler.IR.Valid. The predicate takes the datum, redeemer
   --  and optional ledger context, and returns Boolean. The datum may be a
   --  record, byte string or integer. The redeemer may also be an enumeration
   --  encoded as its zero-based declaration position in integer Data.
   function Render (P : Compiler.IR.Program; Direct_Bool_Case : Boolean := False) return String;
   --  Apply a five-byte-array predicate to the authenticated keys, canonical
   --  spending message and two signatures in a Hydra release.
   function Hydra_Release (P : Compiler.IR.Program; Direct_Bool_Case : Boolean := False) return String;
end M2_Spending;
