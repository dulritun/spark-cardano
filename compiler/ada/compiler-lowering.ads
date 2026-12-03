with Compiler.IR;

package Compiler.Lowering is
   --  P has passed Compiler.IR.Valid. The returned text has no trailing newline.
   -----------------
   -- Render_Term --
   -----------------
   function Render_Term (P : Compiler.IR.Program) return String;
   ------------
   -- Render --
   ------------
   function Render (P : Compiler.IR.Program) return String;
end Compiler.Lowering;
