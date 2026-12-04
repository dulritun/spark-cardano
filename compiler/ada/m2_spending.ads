--  SPDX-License-Identifier: Apache-2.0
--  Unit: M2_Spending (spec)
--  Abstract: Declares Plutus V3 spending script generation for predicates
--    over integer data and record datums.

with Compiler.IR;

package M2_Spending is
   --  P has passed Compiler.IR.Valid. The predicate takes the datum and redeemer
   --  and returns Boolean. The datum may be a record or an integer. The
   --  redeemer is Integer or Big_Integer.
   function Render (P : Compiler.IR.Program) return String;
end M2_Spending;
