--  SPDX-License-Identifier: Apache-2.0
--  Unit: M2_Spending (spec)
--  Abstract: Declares Plutus V3 spending script generation for predicates
--    over signed 32-bit or arbitrary-precision integer data.

with Compiler.IR;

package M2_Spending is
   --  P has passed Compiler.IR.Valid. The predicate takes the datum and redeemer
   --  as Integer or Big_Integer parameters and returns Boolean.
   function Render (P : Compiler.IR.Program) return String;
end M2_Spending;
