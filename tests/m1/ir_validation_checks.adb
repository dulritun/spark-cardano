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
   declare
      Args : constant Binding_Array := ((Bytes_Type, 0), (Int_Type, 0));
      LMS : Node_Array :=
        ((Kind => Variable, Typ => Bytes_Type, Symbol => 1, others => <>),
         (Kind => Variable, Typ => Int_Type, Symbol => 2, others => <>),
         (Kind => Verify_LMS_Op, Typ => Int_Type, A => 1, B => 1, C => 1, others => <>));
   begin
      pragma Assert (Well_Formed (LMS, Args, 2, 3, Int_Type));
      LMS (3).Typ := Bool_Type;  --  LMS preserves the authenticated index.
      pragma Assert (not Well_Formed (LMS, Args, 2, 3, Bool_Type));
      LMS (3).Typ := Int_Type;
      LMS (3).A := 2;
      pragma Assert (not Well_Formed (LMS, Args, 2, 3, Int_Type));
      LMS (3).A := 1;
      LMS (3).B := 2;
      pragma Assert (not Well_Formed (LMS, Args, 2, 3, Int_Type));
      LMS (3).B := 1;
      LMS (3).C := 2;
      pragma Assert (not Well_Formed (LMS, Args, 2, 3, Int_Type));
   end;
   declare
      Helpers : Program;
      Identity : Function_Code;
   begin
      Identity.Parameters := 1;
      Identity.Symbols.Append (Binding'(To_Unbounded_String ("x"), Int_Type, 0));
      Identity.Nodes.Append (Node'(Kind => Variable, Typ => Int_Type, Symbol => 1, others => <>));
      Identity.Root := 1;
      Helpers.Helpers.Append (Helper_Definition'(To_Unbounded_String ("identity"), Identity));
      Helpers.Nodes.Append (Node'(Kind => Int_Literal, Typ => Int_Type, Value => 42, others => <>));
      Helpers.Arguments.Append (1);
      Helpers.Calls.Append (Call_Site'(1, 0, 1));
      Helpers.Nodes.Append (Node'(Kind => Helper_Call, Typ => Int_Type, Symbol => 1, others => <>));
      Helpers.Root := 2;
      pragma Assert (Valid (Helpers));
      Helpers.Arguments.Replace_Element (1, 2);
      pragma Assert (not Valid (Helpers));  --  Call would use its own result.
      Helpers.Arguments.Replace_Element (1, 1);
      Helpers.Nodes (1).Kind := Bool_Literal;
      Helpers.Nodes (1).Typ := Bool_Type;
      Helpers.Nodes (1).Value := 1;
      pragma Assert (not Valid (Helpers));  --  Wrong scalar type for the formal.
      Helpers.Calls (1).Target := 2;
      pragma Assert (not Valid (Helpers));  --  Unknown helper.
   end;
   declare
      Fold : Program;
      Combine : Function_Code;
   begin
      Combine.Parameters := 2;
      Combine.Symbols.Append (Binding'(To_Unbounded_String ("acc"), Ledger_Type, 0));
      Combine.Symbols.Append (Binding'(To_Unbounded_String ("item"), Ledger_Type, 0));
      Combine.Nodes.Append (Node'(Kind => Variable, Typ => Ledger_Type, Symbol => 1, others => <>));
      Combine.Result_Type := Ledger_Type;
      Combine.Root := 1;
      Fold.Helpers.Append (Helper_Definition'(To_Unbounded_String ("keep"), Combine));
      Fold.Nodes.Append (Node'(Kind => Empty_List_Op, Typ => Data_Type, others => <>));
      Fold.Literals.Append (To_Unbounded_String ("42"));
      Fold.Nodes.Append (Node'(Kind => Big_Literal, Typ => Ledger_Type, Symbol => 1, others => <>));
      Fold.Nodes.Append (Node'(Kind => Fold_Integers_Op, Typ => Ledger_Type, A => 1, B => 2, Symbol => 1,
                               others => <>));
      Fold.Root := 3;
      Fold.Result_Type := Ledger_Type;
      pragma Assert (Valid (Fold));
      Fold.Nodes (3).A := 2;  --  The list operand cannot be a ledger integer.
      pragma Assert (not Valid (Fold));
      Fold.Nodes (3).A := 1;
      Fold.Nodes (3).B := 3;  --  A fold cannot supply its own seed.
      pragma Assert (not Valid (Fold));
      Fold.Nodes (3).B := 2;
      Fold.Nodes (3).Symbol := 2;
      pragma Assert (not Valid (Fold));
      Fold.Nodes (3).Symbol := 1;
      Fold.Helpers (1).Code.Symbols (2).Typ := Int_Type;  --  The helper itself remains valid.
      pragma Assert (not Valid (Fold));
      Fold.Helpers (1).Code.Symbols (2).Typ := Ledger_Type;
      Fold.Nodes (3) := (Kind => Fold_Range_Op, Typ => Ledger_Type, A => 2, B => 2, C => 2,
                         Symbol => 1, others => <>);
      pragma Assert (Valid (Fold));
      Fold.Nodes (3).C := 1;  --  The range seed must be a ledger integer.
      pragma Assert (not Valid (Fold));
      Fold.Nodes (3).C := 3;  --  A fold must not consume its own result.
      pragma Assert (not Valid (Fold));
      Fold.Nodes (3).C := 2;
      Fold.Helpers (1).Code.Nodes := Fold.Nodes;
      Fold.Helpers (1).Code.Literals := Fold.Literals;
      Fold.Helpers (1).Code.Root := Fold.Root;
      pragma Assert (not Valid (Fold));  --  The combine function cannot fold with itself.
   end;
   pragma Assert (not Well_Formed (Nodes, Bindings, 1, 0, Int_Type));
   pragma Assert (not Well_Formed (Nodes, Bindings, 1, 4, Bool_Type));
   pragma Assert (Well_Formed (Nodes, Bindings, 1, 4, Int_Type, Datum_Fields => 1));
   pragma Assert (not Well_Formed (Nodes, Bindings, 1, 4, Int_Type, Datum_Fields => 2));
   declare
      Query : Node_Array :=
        ((Kind => Variable, Typ => Bytes_Type, Symbol => 1, others => <>),
         (Kind => Signed_By_Op, Typ => Bool_Type, A => 1, others => <>));
      Formals : Binding_Array := ((Bytes_Type, 0), (Int_Type, 0));
   begin
      pragma Assert (not Well_Formed (Query, Formals, 2, 2, Bool_Type));  --  No context formal.
      Query (1).Typ := Ledger_Type;
      Formals (1).Typ := Ledger_Type;
      Query (2).Kind := Continues_With_Op;
      pragma Assert (Well_Formed (Query, Formals, 2, 2, Bool_Type, Context => Spending));
      Query (2).Kind := Withdraws_Exactly_Op;
      pragma Assert (not Well_Formed (Query, Formals, 2, 2, Bool_Type, Context => Spending));
      for Kind in Signed_By_Op .. Pays_Own_Value_To_Op loop
         Query (2).Kind := Kind;
         Query (1).Typ := (if Kind in Signed_By_Op | Pays_Own_Value_To_Op then Bytes_Type else Ledger_Type);
         Formals (1).Typ := Query (1).Typ;
         pragma Assert (Well_Formed (Query, Formals, 2, 2, Bool_Type, Context => Spending));
         pragma Assert (not Well_Formed (Query, Formals, 1, 2, Bool_Type, Context => Spending));
         Query (1).Typ := Int_Type;
         Formals (1).Typ := Int_Type;
         pragma Assert (not Well_Formed (Query, Formals, 2, 2, Bool_Type, Context => Spending));
      end loop;
      Formals (1).Typ := Bytes_Type;
      Query (1).Typ := Bytes_Type;
      Query (2).Symbol := 1;  --  Cannot select a different binding for the context.
      pragma Assert (not Well_Formed (Query, Formals, 2, 2, Bool_Type, Context => Spending));
      Query (2).Symbol := 0;
      Query (2).A := 2;
      pragma Assert (not Well_Formed (Query, Formals, 2, 2, Bool_Type, Context => Spending));
   end;
   declare
      Query : Node_Array :=
        ((Kind => Variable, Typ => Bytes_Type, Symbol => 1, others => <>),
         (Kind => Variable, Typ => Ledger_Type, Symbol => 2, others => <>),
         (Kind => Mints_Exactly_Op, Typ => Bool_Type, A => 1, B => 2, others => <>));
      Formals : constant Binding_Array := ((Bytes_Type, 0), (Ledger_Type, 0));
   begin
      pragma Assert (Well_Formed (Query, Formals, 2, 3, Bool_Type, Context => Minting));
      pragma Assert (not Well_Formed (Query, Formals, 2, 3, Bool_Type, Context => Spending));
      pragma Assert (not Well_Formed (Query, Formals, 2, 3, Bool_Type));
      --  Even a query outside the root expression must return a Boolean.
      pragma Assert (Well_Formed (Query, Formals, 2, 1, Bytes_Type, Context => Minting));
      Query (3).Typ := Int_Type;
      pragma Assert (not Well_Formed (Query, Formals, 2, 1, Bytes_Type, Context => Minting));
      Query (3).Typ := Bool_Type;
      Query (3).B := 1;  --  A byte string cannot be a quantity.
      pragma Assert (not Well_Formed (Query, Formals, 2, 3, Bool_Type, Context => Minting));
      Query (3).B := 2;
      Query (3).C := 1;
      pragma Assert (not Well_Formed (Query, Formals, 2, 3, Bool_Type, Context => Minting));
      Query (3) := (Kind => Signed_By_Op, Typ => Bool_Type, A => 1, others => <>);
      pragma Assert (Well_Formed (Query, Formals, 2, 3, Bool_Type, Context => Minting));
      Query (3).Kind := Pays_Own_Value_To_Op;
      pragma Assert (not Well_Formed (Query, Formals, 2, 3, Bool_Type, Context => Minting));
   end;
   declare
      Query : Node_Array :=
        ((Kind => Variable, Typ => Output_Reference_Type, Symbol => 1, others => <>),
         (Kind => Consumes_Op, Typ => Bool_Type, A => 1, others => <>));
      Formals : Binding_Array := ((Output_Reference_Type, 0), (Int_Type, 0));
   begin
      pragma Assert (Well_Formed (Query, Formals, 2, 2, Bool_Type, Context => Minting));
      pragma Assert (not Well_Formed (Query, Formals, 2, 2, Bool_Type, Context => Spending));
      Query (1).Typ := Data_Type;
      Formals (1).Typ := Data_Type;
      pragma Assert (not Well_Formed (Query, Formals, 2, 2, Bool_Type, Context => Minting));
      Query (1).Typ := Output_Reference_Type;
      Formals (1).Typ := Output_Reference_Type;
      Query (2) := (Kind => Ref_Index_Op, Typ => Int_Type, A => 1, others => <>);
      pragma Assert (Well_Formed (Query, Formals, 2, 2, Int_Type, Context => Minting));
      Query (2).Kind := Ref_Id_Op;
      pragma Assert (not Well_Formed (Query, Formals, 2, 2, Int_Type, Context => Minting));
      Query (2).Typ := Bytes_Type;
      pragma Assert (Well_Formed (Query, Formals, 2, 2, Bytes_Type, Context => Minting));
   end;
   declare
      Nodes : Node_Array :=
        ((Kind => Own_Reference_Op, Typ => Output_Reference_Type, others => <>),
         (Kind => Input_At_Op, Typ => Transaction_Input_Type, A => 1, others => <>),
         (Kind => Input_Resolved_Op, Typ => Transaction_Output_Type, A => 2, others => <>),
         (Kind => Output_Address_Op, Typ => Address_Type, A => 3, others => <>),
         (Kind => Address_Is_Script_Op, Typ => Bool_Type, A => 4, others => <>),
         (Kind => Input_Reference_Op, Typ => Output_Reference_Type, A => 2, others => <>),
         (Kind => Output_Lovelace_Op, Typ => Ledger_Type, A => 3, others => <>),
         (Kind => Address_Payment_Hash_Op, Typ => Bytes_Type, A => 4, others => <>));
      Bindings : Binding_Array := ((Int_Type, 0), (Int_Type, 0));
   begin
      pragma Assert (Well_Formed (Nodes, Bindings, 2, 5, Bool_Type, Context => Spending));
      pragma Assert (not Well_Formed (Nodes, Bindings, 2, 5, Bool_Type, Context => Minting));
      Nodes (1).Kind := Variable;
      Nodes (1).Symbol := 1;
      Bindings (1).Typ := Output_Reference_Type;
      pragma Assert (Well_Formed (Nodes, Bindings, 2, 5, Bool_Type, Context => Minting));
      Nodes (2).Typ := Bool_Type;
      pragma Assert (not Well_Formed (Nodes, Bindings, 2, 5, Bool_Type, Context => Minting));
      Nodes (2).Typ := Transaction_Input_Type;
      Nodes (7).A := 4;  --  An address does not carry a lovelace amount.
      pragma Assert (not Well_Formed (Nodes, Bindings, 2, 5, Bool_Type, Context => Minting));
      Nodes (7).A := 3;
      Nodes (5) := (Kind => Eq_Op, Typ => Bool_Type, A => 4, B => 4, others => <>);
      pragma Assert (not Well_Formed (Nodes, Bindings, 2, 5, Bool_Type, Context => Minting));
   end;
   declare
      Nodes : Node_Array :=
        ((Kind => Variable, Typ => Int_Type, Symbol => 2, others => <>),
         (Kind => Output_At_Op, Typ => Transaction_Output_Type, A => 1, others => <>),
         (Kind => Output_Lovelace_Op, Typ => Ledger_Type, A => 2, others => <>));
      Formals : Binding_Array := ((Int_Type, 0), (Int_Type, 0));
   begin
      pragma Assert (Well_Formed (Nodes, Formals, 2, 3, Ledger_Type, Context => Spending));
      pragma Assert (Well_Formed (Nodes, Formals, 2, 3, Ledger_Type, Context => Minting));
      pragma Assert (not Well_Formed (Nodes, Formals, 2, 3, Ledger_Type, Context => Rewarding));
      Nodes (2).B := 1;
      pragma Assert (not Well_Formed (Nodes, Formals, 2, 3, Ledger_Type, Context => Spending));
      Nodes (2).B := 0;
      Nodes (2).Typ := Ledger_Type;
      pragma Assert (not Well_Formed (Nodes (1 .. 2), Formals, 2, 2, Ledger_Type, Context => Spending));
      Nodes (2).Typ := Transaction_Output_Type;
      Nodes (1).Typ := Ledger_Type;
      Formals (2).Typ := Ledger_Type;
      pragma Assert (not Well_Formed (Nodes, Formals, 2, 3, Ledger_Type, Context => Spending));
   end;
   declare
      Nodes : Node_Array :=
        ((Kind => Int_Literal, Typ => Int_Type, Value => 0, others => <>),
         (Kind => Output_At_Op, Typ => Transaction_Output_Type, A => 1, others => <>),
         (Kind => Variable, Typ => Bytes_Type, Symbol => 1, others => <>),
         (Kind => Variable, Typ => Bytes_Type, Symbol => 2, others => <>),
         (Kind => Asset_Quantity_Op, Typ => Ledger_Type, A => 2, B => 3, C => 4, others => <>));
      Formals : constant Binding_Array := ((Bytes_Type, 0), (Bytes_Type, 0));
   begin
      pragma Assert (Well_Formed (Nodes, Formals, 2, 5, Ledger_Type, Context => Spending));
      pragma Assert (Well_Formed (Nodes, Formals, 2, 5, Ledger_Type, Context => Minting));
      Nodes (5).A := 3;
      pragma Assert (not Well_Formed (Nodes, Formals, 2, 5, Ledger_Type, Context => Spending));
      Nodes (5).A := 2;
      Nodes (5).B := 1;
      pragma Assert (not Well_Formed (Nodes, Formals, 2, 5, Ledger_Type, Context => Spending));
      Nodes (5).B := 3;
      Nodes (5).C := 0;
      pragma Assert (not Well_Formed (Nodes, Formals, 2, 5, Ledger_Type, Context => Spending));
      Nodes (5).C := 5;
      pragma Assert (not Well_Formed (Nodes, Formals, 2, 5, Ledger_Type, Context => Spending));
      Nodes (5).C := 4;
      Nodes (5).Typ := Int_Type;
      pragma Assert (not Well_Formed (Nodes, Formals, 2, 5, Int_Type, Context => Spending));
   end;
   declare
      Entry_Code : Program;
   begin
      Entry_Code.Symbols.Append (Binding'(To_Unbounded_String ("key"), Bytes_Type, 0));
      Entry_Code.Symbols.Append (Binding'(To_Unbounded_String ("action"), Int_Type, 0));
      Entry_Code.Parameters := 2;
      Entry_Code.Nodes.Append (Node'(Kind => Variable, Typ => Bytes_Type, Symbol => 1, others => <>));
      Entry_Code.Nodes.Append (Node'(Kind => Signed_By_Op, Typ => Bool_Type, A => 1, others => <>));
      Entry_Code.Root := 2;
      Entry_Code.Result_Type := Bool_Type;
      Entry_Code.Context := Spending;
      pragma Assert (Valid (Entry_Code));
      Entry_Code.Helpers.Append (Helper_Definition'(To_Unbounded_String ("hidden"), Function_Code (Entry_Code)));
      pragma Assert (not Valid (Entry_Code));  --  A helper cannot capture the entry's context.
   end;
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

   declare
      Formals : constant Binding_Array := ((Bool_Type, 0), (Bytes_Type, 0));
      Layout  : Layout_Array :=
        ((Kind => Record_Field, others => <>),
         (Kind => Variant_Field, Parent => 1, Symbol => 1, others => <>),
         (Kind => Scalar_Field, Parent => 2, Symbol => 2, When_Tag => 1));
   begin
      pragma Assert (Valid_Layout (Layout, Formals, 2, 0));
      Layout (3).When_Tag := 2;
      pragma Assert (not Valid_Layout (Layout, Formals, 2, 0));
      Layout (3).When_Tag := 1;
      Layout (3).Parent := 1;
      pragma Assert (not Valid_Layout (Layout, Formals, 2, 0));
      Layout (3).Parent := 3;
      pragma Assert (not Valid_Layout (Layout, Formals, 2, 0));
      Layout (3).Parent := 2;
      Layout (3).Symbol := 1;
      pragma Assert (not Valid_Layout (Layout, Formals, 2, 0));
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
