--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Lowering (spec)
--  Abstract: Declares UPLC term and program emission for validated compiler
--    IR.

with Compiler.IR;

package Compiler.Lowering is
   --  P has passed Compiler.IR.Valid. The returned text has no trailing newline.
   function Render_Term (P : Compiler.IR.Program) return String;
   function Render (P : Compiler.IR.Program) return String;
end Compiler.Lowering;
