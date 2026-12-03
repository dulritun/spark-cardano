with M1_IR;

package M1_Lowering is
   --  P has passed M1_IR.Valid. The returned text has no trailing newline.
   function Render_Term (P : M1_IR.Program) return String;
   function Render (P : M1_IR.Program) return String;
end M1_Lowering;
