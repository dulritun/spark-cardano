--  SPDX-License-Identifier: Apache-2.0
--  Unit: IR_Validation_Checks (body)
--  Abstract: Tests IR validation with valid and malformed nodes and bindings.

with Compiler.IR; use Compiler.IR;
with Compiler.IR.Validation; use Compiler.IR.Validation;

procedure IR_Validation_Checks is
   --  A parameter, a local initialized to parameter + 1, and a return of the local.
   Valid_Nodes : constant Node_Array :=
     ((Kind => Variable, Typ => Int_Type, Symbol => 1, others => <>),
      (Kind => Int_Literal, Typ => Int_Type, Value => 1, others => <>),
      (Kind => Add_Op, Typ => Int_Type, A => 1, B => 2, others => <>),
      (Kind => Variable, Typ => Int_Type, Symbol => 2, others => <>));
   Valid_Bindings : constant Binding_Array := ((Int_Type, 0), (Int_Type, 3));
   Nodes : Node_Array := Valid_Nodes;
   Bindings : Binding_Array := Valid_Bindings;
begin
   pragma Assert (Well_Formed (Nodes, Bindings, 1, 4, Int_Type));
   pragma Assert (not Well_Formed (Nodes, Bindings, 1, 0, Int_Type));
   pragma Assert (not Well_Formed (Nodes, Bindings, 1, 4, Bool_Type));

   Nodes (1).Symbol := 2;  --  The local refers to itself through its initializer.
   pragma Assert (not Well_Formed (Nodes, Bindings, 1, 4, Int_Type));
   Nodes (1).Symbol := 3;  --  Unbound variable.
   pragma Assert (not Well_Formed (Nodes, Bindings, 1, 4, Int_Type));
   Nodes := Valid_Nodes;
   Nodes (3).A := 4;       --  Forward expression edge.
   pragma Assert (not Well_Formed (Nodes, Bindings, 1, 4, Int_Type));
   Nodes (3).A := 3;       --  Cyclic expression edge.
   pragma Assert (not Well_Formed (Nodes, Bindings, 1, 4, Int_Type));
   Nodes := Valid_Nodes;
   Nodes (2) := (Kind => Bool_Literal, Typ => Bool_Type, Value => 1, others => <>);
   pragma Assert (not Well_Formed (Nodes, Bindings, 1, 4, Int_Type));
   Nodes := Valid_Nodes;
   Nodes (3).C := 1;       --  Addition has exactly two operands.
   pragma Assert (not Well_Formed (Nodes, Bindings, 1, 4, Int_Type));
   Nodes := Valid_Nodes;
   Bindings (1).Initializer := 2;  --  A parameter has no initializer.
   pragma Assert (not Well_Formed (Nodes, Bindings, 1, 4, Int_Type));
end IR_Validation_Checks;
