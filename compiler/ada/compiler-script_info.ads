--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Script_Info (spec)
--  Abstract: Projects the Conway V3 purpose of redeemer-only scripts and
--    validates the purpose-specific constructors exposed to Ada.

with Compiler.IR;

package Compiler.Script_Info is
   function With_Purpose (Kind : IR.Policy_Context_Kind; Body_Term : String; Direct : Boolean := False; Spending_Only : Boolean := False) return String
     with Pre => Kind in IR.Rewarding .. IR.Multi;
end Compiler.Script_Info;
