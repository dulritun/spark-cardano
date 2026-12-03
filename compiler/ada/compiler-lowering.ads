with Compiler.IR;

package Compiler.Lowering is
   --  P has passed Compiler.IR.Valid. The returned text has no trailing newline.
   function Render_Term (P : Compiler.IR.Program) return String;
   function Render (P : Compiler.IR.Program) return String;
end Compiler.Lowering;
