--  SPDX-License-Identifier: Apache-2.0
--  Unit: M2_Spending (spec)
--  Abstract: Declares Plutus V3 spending script generation for a two-Integer
--    predicate.

with Compiler.IR;

package M2_Spending is
   --  P has passed Compiler.IR.Valid. The predicate takes the datum and redeemer
   --  as two signed Integers and returns Boolean.
   function Render (P : Compiler.IR.Program) return String;
end M2_Spending;
