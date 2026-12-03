with M1_IR;

package M2_Spending is
   --  P has passed M1_IR.Valid. The predicate takes the datum and redeemer
   --  as two signed Integers and returns Boolean.
   function Render (P : M1_IR.Program) return String;
end M2_Spending;
