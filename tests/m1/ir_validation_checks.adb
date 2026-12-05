--  SPDX-License-Identifier: Apache-2.0
--  Unit: IR_Validation_Checks (body)
--  Abstract: Tests IR validation with valid and malformed nodes and bindings.

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Compiler.IR; use Compiler.IR;
with Compiler.IR.Validation; use Compiler.IR.Validation;

--------------------------
-- IR_Validation_Checks --
--------------------------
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
   Ledger : Program;
begin
   pragma Assert (Well_Formed (Nodes, Bindings, 1, 4, Int_Type));
   pragma Assert (not Well_Formed (Nodes, Bindings, 1, 0, Int_Type));
   pragma Assert (not Well_Formed (Nodes, Bindings, 1, 4, Bool_Type));
   pragma Assert (Well_Formed (Nodes, Bindings, 1, 4, Int_Type, Datum_Fields => 1));
   pragma Assert (not Well_Formed (Nodes, Bindings, 1, 4, Int_Type, Datum_Fields => 2));
   declare
      Constant_Result : constant Node_Array :=
        (1 => (Kind => Bool_Literal, Typ => Bool_Type, Value => 1, others => <>));
      Formals : Binding_Array := ((Ledger_Type, 0), (Int_Type, 0), (Bool_Type, 0));
   begin
      pragma Assert (Well_Formed (Constant_Result, Formals, 3, 1, Bool_Type, Datum_Fields => 2));
      pragma Assert (not Well_Formed (Constant_Result, Formals, 3, 1, Bool_Type, Datum_Fields => 3));
      Formals (1).Typ := Bool_Type;
      pragma Assert (not Well_Formed (Constant_Result, Formals, 3, 1, Bool_Type, Datum_Fields => 2));
   end;

   declare
      Actions : Node_Array :=
        ((Kind => Variable, Typ => Enum_Type, Symbol => 2, others => <>),
         (Kind => Enum_Literal, Typ => Enum_Type, Value => 1, others => <>),
         (Kind => Eq_Op, Typ => Bool_Type, A => 1, B => 2, others => <>));
      Formals : constant Binding_Array := ((Int_Type, 0), (Enum_Type, 0));
      Constant_Result : constant Node_Array :=
        (1 => (Kind => Bool_Literal, Typ => Bool_Type, Value => 1, others => <>));
   begin
      pragma Assert (Well_Formed (Actions, Formals, 2, 3, Bool_Type, Enum_Count => 2));
      pragma Assert (not Well_Formed (Actions, Formals, 2, 3, Bool_Type, Enum_Count => 1));
      pragma Assert (not Well_Formed (Constant_Result, Formals, 2, 1, Bool_Type));
      Actions (2).Value := -1;
      pragma Assert (not Well_Formed (Actions, Formals, 2, 3, Bool_Type, Enum_Count => 2));
      Actions (2).Value := 0;
      Actions (2).Typ := Int_Type;
      pragma Assert (not Well_Formed (Actions, Formals, 2, 3, Bool_Type, Enum_Count => 2));
      Actions (2).Kind := Int_Literal;
      pragma Assert (not Well_Formed (Actions, Formals, 2, 3, Bool_Type, Enum_Count => 2));
      Actions (2) := (Kind => Enum_Literal, Typ => Enum_Type, Value => 0, others => <>);
      Actions (3) := (Kind => Add_Op, Typ => Enum_Type, A => 1, B => 2, others => <>);
      pragma Assert (not Well_Formed (Actions, Formals, 2, 3, Enum_Type, Enum_Count => 2));
   end;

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

   Ledger.Literals.Append (To_Unbounded_String ("-123456789012345678901234567890"));
   Ledger.Nodes.Append (Node'(Kind => Big_Literal, Typ => Ledger_Type, Symbol => 1, others => <>));
   Ledger.Nodes.Append (Node'(Kind => Narrow_Op, Typ => Int_Type, A => 1, others => <>));
   Ledger.Nodes.Append (Node'(Kind => Widen_Op, Typ => Ledger_Type, A => 2, others => <>));
   Ledger.Nodes.Append (Node'(Kind => Div_Op, Typ => Ledger_Type, A => 1, B => 3, others => <>));
   Ledger.Root := 4;
   Ledger.Result_Type := Ledger_Type;
   pragma Assert (Valid (Ledger));

   Ledger.Nodes (4).Kind := Rem_Op;
   pragma Assert (Valid (Ledger));
   Ledger.Nodes (4).B := 2;
   pragma Assert (not Valid (Ledger));  --  Remainder with a narrow operand.
   Ledger.Nodes (4).B := 3;
   Ledger.Nodes (3).A := 1;
   pragma Assert (not Valid (Ledger));  --  Widening a ledger operand.
   Ledger.Nodes (3).A := 2;
   Ledger.Nodes (1).Symbol := 2;
   pragma Assert (not Valid (Ledger));  --  One past the literal pool.
   Ledger.Nodes (1).Symbol := 1;
   Ledger.Literals.Replace_Element (1, To_Unbounded_String ("1) (error)"));
   pragma Assert (not Valid (Ledger));  --  Non-numeric UPLC text.
   pragma Assert (Canonical_Decimal ("0"));
   pragma Assert (not Canonical_Decimal ("") and not Canonical_Decimal ("-"));
   pragma Assert (not Canonical_Decimal ("01") and not Canonical_Decimal ("-0"));
end IR_Validation_Checks;
