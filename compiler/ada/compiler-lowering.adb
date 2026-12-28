--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Lowering (body)
--  Abstract: Lowers typed IR to UPLC while preserving checked arithmetic and
--    Ada evaluation order.

with Ada.Containers.Vectors;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Addition_Lowering;
with Compiler.Composite_Data;
with Compiler.ML_DSA;
with Compiler.Data_Decoding; use Compiler.Data_Decoding;
with Compiler.Raw_Data;
with Compiler.Ledger_Context;

package body Compiler.Lowering is
   use Compiler.IR;

   Choose      : constant String := "(force (builtin ifThenElse))";
   Conditional : constant String := "(force [" & Choose & " ";
   True_Term   : constant String := "(con bool True)";
   False_Term  : constant String := "(con bool False)";
   Negate_Bool : constant String :=
     " (delay " & False_Term & ") (delay " & True_Term & ")])";

   -------------
   -- Decimal --
   -------------
   function Decimal (Value : Integer) return String is
      Text : constant String := Integer'Image (Value);
   begin
      if Value < 0 then
         return Text;
      end if;
      return Text (Text'First + 1 .. Text'Last);
   end Decimal;

   --  Bind the mathematical result once, then test both signed Integer bounds.
   --  Both comparisons are total. Delay forcing the tagged error until failure.
   Range_Check : constant String :=
     "(lam n " & Conditional &
     "[" & Choose & " [(builtin lessThanEqualsInteger) (con integer " & Decimal (Integer'First) & ") n] " &
     "[(builtin lessThanEqualsInteger) n (con integer " & Decimal (Integer'Last) & ")] " & False_Term & "] " &
     "(delay n) (delay (force [(force (builtin trace)) " &
     "(con string ""spark-cardano:integer-overflow"") (delay (error))]))]))";

   ------------
   -- Binder --
   ------------
   function Binder (Symbol : Positive) return String is
     ("v" & Decimal (Symbol - 1));

   ------------------
   -- Enum_Ordinal --
   ------------------
   function Enum_Ordinal (Name : String; Count : Positive) return String is
     (Require ("[(builtin lessThanEqualsInteger) (con integer 0) " & Name & "]",
               Require ("[(builtin lessThanInteger) " & Name & " (con integer " &
                        Decimal (Count) & ")]", Name)));

   ------------------
   -- Record_Datum --
   ------------------
   function Record_Datum (P : Program; Body_Term : String) return String is
      Fields : Field_Names (1 .. P.Datum_Fields);
      Term   : Unbounded_String := To_Unbounded_String (Body_Term);
   begin
      --  Bind decoded integers to the same numbered names as scalar formals.
      --  Strict application checks unused fields as well as referenced fields.
      for I in reverse Fields'Range loop
         Fields (I) := To_Unbounded_String ("field" & Decimal (I));
         Term := To_Unbounded_String
           (Decode_Integer (To_String (Fields (I)), Binder (I), To_String (Term),
                            P.Symbols (I).Typ));
      end loop;
      return "(lam datum " & Constructor ("datum", "0", Fields, To_String (Term)) & ")";
   end Record_Datum;

   type Piece_Kind is (Expression, Fragment);
   type Piece (Kind : Piece_Kind := Expression) is record
      case Kind is
         when Expression => Id   : Positive;
         when Fragment   => Text : Unbounded_String;
      end case;
   end record;
   package Piece_Vectors is new Ada.Containers.Vectors (Positive, Piece);

   type Helper_Numbers is array (Positive range <>) of Natural;
   type Helper_Terms is array (Positive range <>) of Unbounded_String;
   type Marks is array (Positive range <>) of Boolean;

   ------------------
   -- Mark_Callees --
   ------------------
   procedure Mark_Callees (Code : Function_Code; Used : in out Helper_Numbers) is
      Live : Marks (1 .. Code.Nodes.Last_Index) := (others => False);
   begin
      Live (Code.Root) := True;
      for I in 1 .. Code.Symbols.Last_Index when I > Code.Parameters loop
         Live (Code.Symbols (I).Initializer) := True;
      end loop;
      --  Operands always precede their users. One backwards pass visits
      --  shared subexpressions once, even for deeply nested calls.
      for I in reverse Live'Range when Live (I) loop
         declare
            N : constant Node := Code.Nodes (I);
         begin
            if N.Kind = Helper_Call then
               declare
                  Site : constant Call_Site := Code.Calls (N.Symbol);
               begin
                  Used (Site.Target) := Used (Site.Target) + 1;
                  for J in 1 .. Site.Last - Site.Before_First loop
                     Live (Code.Arguments (Site.Before_First + J)) := True;
                  end loop;
               end;
            else
               if N.Kind in Find_Op | Exactly_One_Op | Fold_Integers_Op | Fold_Range_Op then
                  Used (N.Symbol) := Used (N.Symbol) + 1;
               end if;
               if N.A /= 0 then
                  Live (N.A) := True;
               end if;
               if N.B /= 0 then
                  Live (N.B) := True;
               end if;
               if N.C /= 0 then
                  Live (N.C) := True;
               end if;
            end if;
         end;
      end loop;
   end Mark_Callees;

   ---------------
   -- Unit_Term --
   ---------------
   function Unit_Term (P : Program; Refs : Helper_Terms; Output_References_Checked : Boolean := False;
                       Direct_Bool_Case : Boolean := False; Spending_Only : Boolean := False; Split_Context : Boolean := False)
     return String is
      Output : Unbounded_String;
      Parameter_Prefix : Unbounded_String;
      Queries : Ledger_Context.Query_Set := (others => False);
      Stack  : Piece_Vectors.Vector;
      With_Stake : constant Boolean := (for some N of P.Nodes => N.Kind in Address_Has_Stake_Op .. Stake_Cert_Op);
      With_Assets : constant Boolean := (for some N of P.Nodes => N.Kind = Asset_Quantity_Op);
      Needs_Check : constant Boolean :=
        (for some N of P.Nodes =>
           N.Typ = Int_Type and then N.Kind in Add_Op | Sub_Op | Mul_Op | Neg_Op | Narrow_Op);

      ---------
      -- Put --
      ---------
      procedure Put (Text : String) is
      begin
         Append (Output, Text);
      end Put;

      ----------
      -- Push --
      ----------
      procedure Push (Text : String) is
      begin
         Stack.Append (Piece'(Fragment, To_Unbounded_String (Text)));
      end Push;

      ----------
      -- Push --
      ----------
      procedure Push (Id : Positive) is
      begin
         Stack.Append (Piece'(Expression, Id));
      end Push;

      --  Emit the prefix now. Visit operands and their delimiters in textual
      --  order using an explicit stack, including for deeply left-nested sums.
      -----------
      -- Unary --
      -----------
      procedure Unary (Prefix : String; A : Positive; Suffix : String) is
      begin
         Put (Prefix);
         Push (Suffix);
         Push (A);
      end Unary;

      ------------
      -- Binary --
      ------------
      procedure Binary
        (Prefix : String; A : Positive; Between : String; B : Positive; Suffix : String)
      is
      begin
         Push (Suffix);
         Push (B);
         Unary (Prefix, A, Between);
      end Binary;

      -------------
      -- Compare --
      -------------
      procedure Compare (N : Node) is
         Left  : Positive := N.A;
         Right : Positive := N.B;
         Builtin : constant String :=
           (case N.Kind is
               when Eq_Op | Ne_Op =>
                 (if P.Nodes (Left).Typ = Bytes_Type then "equalsByteString"
                  elsif P.Nodes (Left).Typ in Data_Type | Output_Reference_Type then "equalsData"
                  else "equalsInteger"),
               when Lt_Op | Gt_Op => "lessThanInteger",
               when Le_Op | Ge_Op => "lessThanEqualsInteger",
               when others       => raise Program_Error);
      begin
         if N.Kind in Gt_Op | Ge_Op then
            Left := N.B;
            Right := N.A;
         elsif N.Kind = Ne_Op then
            Put (Conditional);
            Push (Negate_Bool);
         end if;
         Put ("[(builtin " & Builtin & ") ");
         if P.Nodes (Left).Typ = Bool_Type then
            --  Both operands of equality are evaluated, even if the left is
            --  False. The branches selecting Boolean positions are constants.
            declare
               Prefix : constant String := "[" & Choose & " ";
               Suffix : constant String := " (con integer 1) (con integer 0)]";
            begin
               Binary (Prefix, Left, Suffix & " " & Prefix, Right, Suffix & "]");
            end;
         else
            Binary ("", Left, " ", Right, "]");
         end if;
      end Compare;

      --  Keep intermediate lists unboxed only on a known producer chain.
      --  Schedule heads in source order and decode the unknown tail once.
      --------------------
      -- Push_Data_List --
      --------------------
      procedure Push_Data_List (Root : Positive) is
         Cursor : Positive := Root;
         --  Limit fusion to a bounded prefix and retain the normal tail
         --  lowering for larger expressions.
         Items : array (1 .. 8) of Positive;
         Heads : Natural := 0;
      begin
         while P.Nodes (Cursor).Kind = Prepend_Op loop
            Heads := Heads + 1;
            Items (Heads) := P.Nodes (Cursor).A;
            Cursor := P.Nodes (Cursor).B;
            Push ("]");
            exit when Heads = Items'Length;
         end loop;
         if P.Nodes (Cursor).Kind = Empty_List_Op then
            Push ("(con (list data) [])");
         else
            Push ("]");
            Push (Cursor);
            Push ("[(builtin unListData) ");
         end if;
         for J in reverse 1 .. Heads loop
            Push (" ");
            Push (Items (J));
            Push ("[(force (builtin mkCons)) ");
         end loop;
      end Push_Data_List;

      -----------
      -- Visit --
      -----------
      procedure Visit (N : Node) is
      begin
         case N.Kind is
            when Int_Literal | Enum_Literal =>
               Put ("(con integer " & Decimal (N.Value) & ")");
            when Big_Literal =>
               Put ("(con integer " & To_String (P.Literals (N.Symbol)) & ")");
            when Bool_Literal =>
               Put ((if N.Value = 1 then True_Term else False_Term));
            when Variable =>
               if not P.Layout.Is_Empty and then N.Symbol <= P.Datum_Fields then
                  Put ("(force " & Binder (N.Symbol) & ")");
               else
                  Put (Binder (N.Symbol));
               end if;
            when Bytes_Length_Op =>
               Unary ("[(builtin lengthOfByteString) ", N.A, "]");
            when Ref_Id_Op | Ref_Index_Op =>
               --  The policy wrapper already checked the complete reference.
               declare
                  Fields : constant String := "[(force (force (builtin sndPair))) [(builtin unConstrData) ";
                  Head   : constant String := "[(force (builtin headList)) ";
               begin
                  if N.Kind = Ref_Id_Op then
                     Unary ("[(builtin unBData) " & Head & Fields, N.A, "]]]]");
                  else
                     Unary ("[(builtin unIData) " & Head & "[(force (builtin tailList)) " & Fields, N.A, "]]]]]");
                  end if;
               end;
            when Address_Has_Stake_Op .. Stake_Cert_Op =>
               declare
                  Pick : constant String :=
                    (case N.Kind is
                        when Address_Has_Stake_Op => "present",
                        when Address_Has_Credential_Op => "direct",
                        when Address_Stake_Pointer_Op => "pointer",
                        when Address_Stake_Script_Op => "[(force credential) (lam script (lam hash script))]",
                        when Stake_Slot_Op .. Stake_Cert_Op =>
                          "[(force coordinates) (lam s (lam t (lam c " &
                          (if N.Kind = Stake_Slot_Op then "s" elsif N.Kind = Stake_Tx_Op then "t" else "c") & ")))]",
                        when Address_Stake_Hash_Op => "[(force credential) (lam script (lam hash hash))]",
                        when others => raise Program_Error);
               begin
                  Unary ("[[", N.A, " (lam first (lam second (lam stake stake)))] " &
                         "(lam present (lam direct (lam pointer (lam credential (lam coordinates " & Pick & ")))))]");
               end;
            when Input_Reference_Op | Output_Address_Op | Address_Is_Script_Op =>
               Unary ("[", N.A, (if (N.Kind = Output_Address_Op and then With_Assets)
                                   or else (N.Kind = Address_Is_Script_Op and then With_Stake)
                                 then " (lam first (lam second (lam assets first)))]"
                                 else " (lam first (lam second first))]"));
            when Input_Resolved_Op | Output_Lovelace_Op | Address_Payment_Hash_Op =>
               Unary ("[", N.A, (if (N.Kind = Output_Lovelace_Op and then With_Assets)
                                   or else (N.Kind = Address_Payment_Hash_Op and then With_Stake)
                                 then " (lam first (lam second (lam assets second)))]"
                                 else " (lam first (lam second second))]"));
            when Raw_Field_Op =>
               Put ("field" & Decimal (N.Value));
            when Data_Operation =>
               if Direct_Bool_Case then
                  if N.Kind in Element_Op | Field_Op | Map_Key_Op | Map_Value_Op and then P.Nodes (N.B).Kind = Int_Literal
                    and then P.Nodes (N.B).Value >= 0
                  then
                     declare
                        Parts : constant Raw_Data.Projection :=
                          Raw_Data.Projection_At (N.Kind, P.Nodes (N.B).Value);
                     begin
                        Unary (To_String (Parts.Prefix), N.A, To_String (Parts.Suffix));
                     end;
                     return;
                  elsif N.Kind = Make_Constructor_Op and then P.Nodes (N.B).Kind = Empty_List_Op
                    and then P.Nodes (N.A).Kind = Big_Literal
                    and then To_String (P.Literals (P.Nodes (N.A).Symbol)) in "0" | "1"
                  then
                     Put ("(con data (Constr " & To_String (P.Literals (P.Nodes (N.A).Symbol)) & " []))");
                     return;
                  elsif N.Kind = Make_Constructor_Op then
                     Push ("]");
                     Push_Data_List (N.B);
                     Unary ("[(builtin constrData) ", N.A, " ");
                     return;
                  end if;
               end if;
               if N.A = 0 then
                  Put (Raw_Data.Operation (N.Kind, Direct_Bool_Case));
               else
                  Put ("[" & Raw_Data.Operation (N.Kind, Direct_Bool_Case) & " ");
                  Push ("]");
               end if;
               if N.C /= 0 then
                  Push (N.C);
                  Push (" ");
               end if;
               if N.B /= 0 then
                  Push (N.B);
                  Push (" ");
               end if;
               if N.A /= 0 then
                  Push (N.A);
               end if;
            when SHA2_256_Op => Unary ("[(builtin sha2_256) ", N.A, "]");
            when Blake2b_224_Op => Unary ("[(builtin blake2b_224) ", N.A, "]");
            when Blake2b_256_Op => Unary ("[(builtin blake2b_256) ", N.A, "]");
            when Verify_ML_DSA_44_Op =>
               Put ("[" & Compiler.ML_DSA.Verifier & " ");
               Push ("]");
               Push (N.C);
               Push (" ");
               Push (N.B);
               Push (" ");
               Push (N.A);
            when Verify_Ed25519_Op =>
               --  Evaluate every Ada actual once before the length guards. A
               --  malformed key or signature has a total Boolean result.
               Put ("[(lam k (lam m (lam s (force [(force (builtin ifThenElse)) " &
                 "[(builtin equalsInteger) [(builtin lengthOfByteString) k] (con integer 32)] " &
                 "(delay (force [(force (builtin ifThenElse)) " &
                 "[(builtin equalsInteger) [(builtin lengthOfByteString) s] (con integer 64)] " &
                 "(delay [(builtin verifyEd25519Signature) k m s]) (delay (con bool False))])) " &
                 "(delay (con bool False))])))) ");
               Push ("]");
               Push (N.C);
               Push (" ");
               Push (N.B);
               Push (" ");
               Push (N.A);
            when Context_Query =>
               Queries (N.Kind) := True;
               if N.Kind = Asset_Quantity_Op then
                  Push ("]");
                  Push (N.C);
                  Binary ("[" & Ledger_Context.Query_Name (N.Kind) & " ", N.A, " ", N.B, " ");
               elsif N.Kind = Mints_Exactly_Op then
                  Binary ("[" & Ledger_Context.Query_Name (N.Kind) & " ", N.A, " ", N.B, "]");
               elsif N.Kind = Own_Reference_Op then
                  Put ("(force " & Ledger_Context.Query_Name (N.Kind) & ")");
               else
                  Unary ("[" & Ledger_Context.Query_Name (N.Kind) & " ", N.A, "]");
               end if;
            when Seq_Op =>
               --  UPLC evaluates the strict argument before entering the body.
               Binary ("[(lam ignored ", N.B, ") ", N.A, "]");
            when Fold_Range_Op =>
               Push (" " & To_String (Refs (N.Symbol)) & "]");
               Push (N.C);
               Binary ("[" & Raw_Data.Fold_Range & " ", N.A, " ", N.B, " ");
            when Find_Op | Exactly_One_Op =>
               Binary ("[" & Raw_Data.Search (N.Kind = Exactly_One_Op, Direct_Bool_Case) & " ", N.A, " ", N.B,
                       " " & To_String (Refs (N.Symbol)) & "]");
            when Fold_Integers_Op =>
               Binary ("[" & Raw_Data.Fold_Integers & " ", N.A, " ", N.B,
                       " " & To_String (Refs (N.Symbol)) & "]");
            when Helper_Call =>
               declare
                  Site : constant Call_Site := P.Calls (N.Symbol);
               begin
                  if Site.Last > Site.Before_First then
                     Put ("[");
                     Push ("]");
                     for Offset in reverse 1 .. Site.Last - Site.Before_First loop
                        Push (P.Arguments (Site.Before_First + Offset));
                        Push (" ");
                     end loop;
                  end if;
                  Put (To_String (Refs (Site.Target)));
               end;
            when Add_Op | Sub_Op | Mul_Op | Div_Op | Rem_Op | Neg_Op =>
               declare
                  Builtin : constant String :=
                    (case N.Kind is
                        when Add_Op => "addInteger",
                        when Sub_Op | Neg_Op => "subtractInteger",
                        when Mul_Op => "multiplyInteger",
                        --  Ada rounds division towards zero and gives rem
                        --  the dividend's sign. Both builtins fail on zero.
                        when Div_Op => "quotientInteger",
                        when Rem_Op => "remainderInteger",
                        when others => raise Program_Error);
                  Prefix : constant String := (if N.Typ = Int_Type then "[checked " else "")
                    & "[(builtin " & Builtin & ") ";
                  Suffix : constant String := (if N.Typ = Int_Type then "]]" else "]");
               begin
                  if N.Kind = Neg_Op then
                     Unary (Prefix & "(con integer 0) ", N.A, Suffix);
                  else
                     Binary (Prefix, N.A, " ", N.B, Suffix);
                  end if;
               end;
            when Widen_Op =>
               Push (N.A);
            when Narrow_Op =>
               Unary ("[checked ", N.A, "]");
            when Not_Op =>
               if Direct_Bool_Case then
                  Unary ("(case ", N.A, " " & True_Term & " " & False_Term & ")");
               else
                  Unary (Conditional, N.A, Negate_Bool);
               end if;
            when And_Then_Op =>
               if Direct_Bool_Case then
                  Binary ("(case ", N.A, " " & False_Term & " ", N.B, ")");
               else
                  Binary (Conditional, N.A, " (delay ", N.B, ") (delay " & False_Term & ")])");
               end if;
            when Or_Else_Op =>
               if Direct_Bool_Case then
                  Binary ("(case ", N.A, " ", N.B, " " & True_Term & ")");
               else
                  Binary (Conditional, N.A, " (delay " & True_Term & ") (delay ", N.B, ")])");
               end if;
            when Eq_Op | Ne_Op | Lt_Op | Le_Op | Gt_Op | Ge_Op =>
               Compare (N);
            when If_Op =>
               if Direct_Bool_Case then
                  Put ("(case ");
                  Push (")");
                  Push (N.B);
                  Push (" ");
                  Push (N.C);
                  Push (" ");
                  Push (N.A);
               else
                  Push (")])");
                  Push (N.C);
                  Binary (Conditional, N.A, " (delay ", N.B, ") (delay ");
               end if;
         end case;
      end Visit;

      ---------------------
      -- Emit_Expression --
      ---------------------
      procedure Emit_Expression (Id : Positive) is
      begin
         Push (Id);
         while not Stack.Is_Empty loop
            declare
               Next : constant Piece := Stack.Last_Element;
            begin
               Stack.Delete_Last;
               case Next.Kind is
                  when Fragment   => Append (Output, Next.Text);
                  when Expression => Visit (P.Nodes (Next.Id));
               end case;
            end;
         end loop;
      end Emit_Expression;
   begin
      --  Projections and both output producers must always agree on the view
      --  shape, including when an asset query was folded out of the root.
      Queries (Asset_Quantity_Op) := With_Assets;
      if Needs_Check then
         Put ("[(lam checked ");
      end if;
      for I in 1 .. P.Symbols.Last_Index when I > P.Datum_Fields loop
         if I <= P.Parameters and then P.Symbols (I).Typ = Enum_Type then
            --  The raw calling convention supplies an integer position. Bind
            --  the checked value strictly, even when the formal is unused.
            Put ("(lam ordinal [");
         elsif I <= P.Parameters and then P.Symbols (I).Typ = Bytes_Type then
            Put ("(lam bytesArg [");
         elsif I <= P.Parameters and then P.Symbols (I).Typ = Output_Reference_Type and then not Output_References_Checked then
            Put ("(lam refArg [");
         elsif I > P.Parameters then
            Put ("[");
         end if;
         Put ("(lam " & Binder (I) & " ");
         if P.Context /= No_Context and then I = P.Parameters then
            --  The ledger context follows the ordinary formals. Render the
            --  body first to discover precisely which query definitions it needs.
            Parameter_Prefix := Output;
            Output := Null_Unbounded_String;
         end if;
      end loop;
      if P.Result_Width >= 0 then
         Put ("[(lam returned " & Checked_Bytes ("returned", P.Result_Width) & ") ");
      end if;
      Emit_Expression (P.Root);
      if P.Result_Width >= 0 then
         Put ("]");
      end if;
      for I in reverse 1 .. P.Symbols.Last_Index when I > P.Datum_Fields loop
         if P.Context /= No_Context and then I = P.Parameters then
            Output := Parameter_Prefix & Ledger_Context.With_Formal (P.Context, Queries, To_String (Output), With_Stake, Direct_Bool_Case, Spending_Only, Split_Context);
         end if;
         Put (")");
         if I <= P.Parameters and then P.Symbols (I).Typ = Enum_Type then
            Put (" " & Enum_Ordinal ("ordinal", P.Enum_Count) & "])");
         elsif I <= P.Parameters and then P.Symbols (I).Typ = Bytes_Type then
            Put (" " & Checked_Bytes ("bytesArg", Width_Of (P, I)) & "])");
         elsif I <= P.Parameters and then P.Symbols (I).Typ = Output_Reference_Type and then not Output_References_Checked then
            Put (" " & Checked_Output_Reference ("refArg") & "])");
         elsif I > P.Parameters then
            --  Strict lambda application evaluates each local once at its
            --  declaration, including a local absent from the function result.
            Put (" ");
            if Width_Of (P, I) >= 0 then
               Put ("[(lam init " & Checked_Bytes ("init", Width_Of (P, I)) & ") ");
            end if;
            Emit_Expression (P.Symbols (I).Initializer);
            if Width_Of (P, I) >= 0 then
               Put ("]");
            end if;
            Put ("]");
         end if;
      end loop;
      if Needs_Check then
         Put (") " & Range_Check & "]");
      end if;
      if not P.Layout.Is_Empty then
         return Compiler.Composite_Data.Record_Term (P, To_String (Output));
      elsif P.Datum_Fields > 0 then
         return Record_Datum (P, To_String (Output));
      end if;
      return To_String (Output);
   end Unit_Term;

   -----------------
   -- Render_Term --
   -----------------
   function Render_Term (P : Program; Output_References_Checked : Boolean := False;
                         Direct_Bool_Case : Boolean := False; Spending_Only : Boolean := False; Split_Context : Boolean := False) return String is
      Used : Helper_Numbers (1 .. P.Helpers.Last_Index) := (others => 0);
      Refs, Definitions : Helper_Terms (Used'Range);
      Numbers : Helper_Numbers (Used'Range);
      Count : Natural := 0;
      Term : Unbounded_String;
   begin
      if not P.Helpers.Is_Empty then
         Mark_Callees (Function_Code (P), Used);
         for I in reverse Used'Range when Used (I) > 0 loop
            Mark_Callees (P.Helpers (I).Code, Used);
         end loop;
      end if;
      --  Earlier helper definitions are the only free variables of an
      --  emitted helper. Keep shared definitions outside all user binders.
      for I in Used'Range when Used (I) > 0 loop
         declare
            Helper : constant Program := (P.Helpers (I).Code with others => <>);
            Value : constant String := Unit_Term (Helper, Refs, Direct_Bool_Case => Direct_Bool_Case);
            Lazy : constant Boolean := not Direct_Bool_Case or else Helper.Parameters = 0;
         begin
            if Direct_Bool_Case and then Used (I) = 1 and then Value'Length <= 1024 then
               Refs (I) := To_Unbounded_String (Value);
            else
               Count := Count + 1;
               Numbers (I) := Count;
               Refs (I) := To_Unbounded_String
                 (if Lazy then "(force helper" & Decimal (Count) & ")" else "helper" & Decimal (Count));
               Definitions (I) := To_Unbounded_String (if Lazy then "(delay " & Value & ")" else Value);
            end if;
         end;
      end loop;
      Term := To_Unbounded_String (Unit_Term (P, Refs, Output_References_Checked, Direct_Bool_Case, Spending_Only, Split_Context));
      for I in reverse Used'Range when Length (Definitions (I)) > 0 loop
         Term := To_Unbounded_String
           (Bind ("helper" & Decimal (Numbers (I)), To_String (Definitions (I)), To_String (Term)));
      end loop;
      return To_String (Term);
   end Render_Term;

   ------------
   -- Render --
   ------------
   function Render (P : Program) return String is
      Root : constant Node := P.Nodes (P.Root);
   begin
      --  Retain the proved single-threshold lowering for precisely x + k.
      if P.Context = No_Context and then P.Datum_Fields = 0 and then P.Parameters = 1
        and then P.Symbols.Last_Index = 1 and then Root.Kind = Add_Op
        and then Root.Typ = Int_Type
        and then P.Nodes (Root.A).Kind = Variable and then P.Nodes (Root.A).Symbol = 1
        and then P.Nodes (Root.B).Kind = Int_Literal and then P.Nodes (Root.B).Value >= 0
      then
         return Addition_Lowering.Render (P.Nodes (Root.B).Value);
      end if;
      return "(program 1.0.0 " & Render_Term (P) & ")";
   end Render;
end Compiler.Lowering;
