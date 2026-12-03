with Compiler.IR;

package M2_Spending is
   --  P has passed Compiler.IR.Valid. The predicate takes the datum and redeemer
   --  as two signed Integers and returns Boolean.
   ------------
   -- Render --
   ------------
   function Render (P : Compiler.IR.Program) return String;
end M2_Spending;
