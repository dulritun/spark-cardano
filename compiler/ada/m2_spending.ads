--  SPDX-License-Identifier: Apache-2.0
--  Unit: M2_Spending (spec)
--  Abstract: Declares Plutus V3 spending script generation for predicates
--    over integer data, byte strings, and composite datums.

with Compiler.IR;

package M2_Spending is
   --  P has passed Compiler.IR.Valid. The predicate takes the datum and redeemer
   --  and returns Boolean. The datum may be a record, a byte string, or an
   --  integer. The redeemer may also be a byte string or an enumeration
   --  encoded as its zero-based declaration position in integer Data.
   function Render (P : Compiler.IR.Program) return String;
end M2_Spending;
