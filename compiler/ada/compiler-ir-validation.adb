--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.IR.Validation (body)
--  Abstract: Checks operand types, node references, binding scope and the
--    result type.

package body Compiler.IR.Validation with SPARK_Mode is
   ------------------
   -- Valid_Layout --
   ------------------
   function Valid_Layout
     (Layout : Layout_Array; Symbols : Binding_Array; Datum_Fields, Enum_Count : Natural)
      return Boolean
   is
      Seen : array (1 .. Natural'Min (Datum_Fields, Symbols'Last)) of Boolean := (others => False);
      Has_Guarded_Child : array (Layout'Range) of Boolean := (others => False);
   begin
      if Layout'Length = 0 then
         return True;
      elsif Datum_Fields = 0 or else Datum_Fields > Symbols'Last
        or else Layout (1).Kind = Scalar_Field or else Layout (1).Parent /= 0
        or else Layout (1).When_Tag /= -1 or else
          (for some I in 2 .. Layout'Last => Layout (I).Parent not in 1 .. I - 1)
      then
         return False;
      end if;
      for I in Layout'Range loop
         declare
            Item : constant Layout_Node := Layout (I);
         begin
            if I > 1 and then (Layout (Item.Parent).Kind = Scalar_Field or else Item.When_Tag < -1) then
               return False;
            elsif I > 1 and then Item.When_Tag = -1 then
               if Has_Guarded_Child (Item.Parent) then
                  return False;
               end if;
            elsif I > 1 then
               declare
                  Parent : constant Layout_Node := Layout (Item.Parent);
               begin
                  if Parent.Kind /= Variant_Field or else Parent.Symbol not in Symbols'Range
                    or else (if Symbols (Parent.Symbol).Typ = Bool_Type
                             then Item.When_Tag > 1 else Item.When_Tag >= Enum_Count)
                  then
                     return False;
                  end if;
                  Has_Guarded_Child (Item.Parent) := True;
               end;
            end if;
            if Item.Kind = Record_Field then
               if Item.Symbol /= 0 then
                  return False;
               end if;
            elsif Item.Symbol not in Seen'Range or else Seen (Item.Symbol) then
               return False;
            else
               if (Item.Kind = Scalar_Field and then Symbols (Item.Symbol).Typ not in
                       Int_Type | Ledger_Type | Bytes_Type)
                 or else (Item.Kind = Variant_Field and then
                    (Symbols (Item.Symbol).Typ not in Bool_Type | Enum_Type
                     or else (Symbols (Item.Symbol).Typ = Enum_Type and then Enum_Count = 0)))
               then
                  return False;
               end if;
               Seen (Item.Symbol) := True;
            end if;
         end;
      end loop;
      return (for all Bound of Seen => Bound);
   end Valid_Layout;

   -----------------------
   -- Canonical_Decimal --
   -----------------------
   function Canonical_Decimal (Text : String) return Boolean is
      First_Digit : Integer := Text'First;
   begin
      if Text = "0" then
         return True;
      elsif Text'Length = 0 then
         return False;
      elsif Text (First_Digit) = '-' then
         if First_Digit = Text'Last then
            return False;
         end if;
         First_Digit := First_Digit + 1;
      end if;
      return Text (First_Digit) in '1' .. '9' and then
        (for all I in First_Digit .. Text'Last => Text (I) in '0' .. '9');
   end Canonical_Decimal;

   -----------------
   -- Well_Formed --
   -----------------
   function Well_Formed
     (Nodes : Node_Array; Symbols : Binding_Array; Parameters, Root : Natural;
      Result_Type : Scalar_Type; Literal_Count, Datum_Fields, Enum_Count : Natural := 0;
      Has_Layout : Boolean := False;
      Calls : Call_Array := (1 .. 0 => <>); Arguments : Argument_Array := (1 .. 0 => 1);
      Context : Context_Kind := No_Context; Combiners : Combiner_Array := (1 .. 0 => Other))
      return Boolean
   is
      --  The guard and postcondition use the same query predicate. Prove their
      --  agreement without expanding every script purpose inside Well_Formed.
      pragma Annotate (GNATprove, Hide_Info, "Expression_Function_Body", Valid_Context_Queries);

      --  Highest binding referenced anywhere in a node's expression.
      type Scope_Array is array (Positive range <>) of Natural;
      Scope : Scope_Array (Nodes'Range) := (others => 0);
   begin
      if Root not in Nodes'Range or else Nodes (Root).Typ /= Result_Type
        or else Parameters > Symbols'Length or else Datum_Fields > Parameters
        or else Result_Type in Ledger_View
        or else (for some I in 1 .. Parameters => Symbols (I).Typ in Ledger_View)
        or else (Context = Spending and then
                   (if Datum_Fields = 0 then Parameters /= 2 else Parameters - Datum_Fields /= 1))
        or else (Context in Minting .. Raw_Transaction and then Datum_Fields >= Parameters)
        or else not Valid_Context_Queries (Nodes, Context)
        or else (not Has_Layout and then (for some I in 1 .. Datum_Fields =>
                   Symbols (I).Typ not in Int_Type | Ledger_Type))
        or else (for some N of Nodes =>
                   N.Kind = Enum_Literal and then
                     (N.Typ /= Enum_Type or else N.Value < 0 or else N.Value >= Enum_Count))
      then
         return False;
      end if;

      for I in Nodes'Range loop
         declare
            N : constant Node := Nodes (I);
         begin
            if (N.Kind not in Variable | Big_Literal | Helper_Call | Find_Op | Exactly_One_Op | Fold_Integers_Op | Fold_Range_Op and then N.Symbol /= 0)
              or else (N.Kind not in Int_Literal | Bool_Literal | Enum_Literal | Raw_Field_Op and then N.Value /= 0)
              or else (N.Typ = Enum_Type and then Enum_Count = 0)
            then
               return False;
            end if;
            case N.Kind is
               when Own_Reference_Op =>
                  if N.A /= 0 or else N.B /= 0 or else N.C /= 0 then
                     return False;
                  end if;
               when Raw_Field_Op =>
                  if Context /= Raw_Transaction or else N.Value not in 0 .. 17 or else N.Typ /= Data_Type
                    or else N.A /= 0 or else N.B /= 0 or else N.C /= 0
                  then
                     return False;
                  end if;
               when Data_Operation =>
                  if N.Typ /= Data_Result (N.Kind) then
                     return False;
                  end if;
                  declare
                     Operands : constant array (1 .. 3) of Natural := (N.A, N.B, N.C);
                  begin
                     for J in Operands'Range loop
                        if J <= Data_Arity (N.Kind) then
                           if Operands (J) not in 1 .. I - 1
                             or else Nodes (Operands (J)).Typ /= Data_Operand (N.Kind, J)
                           then
                              return False;
                           end if;
                           Scope (I) := Natural'Max (Scope (I), Scope (Operands (J)));
                        elsif Operands (J) /= 0 then
                           return False;
                        end if;
                     end loop;
                  end;
               when Find_Op | Exactly_One_Op =>
                  if N.Symbol not in Combiners'Range or else Combiners (N.Symbol) /= Predicate
                    or else N.Typ /= (if N.Kind = Find_Op then Data_Type else Bool_Type)
                    or else N.A not in 1 .. I - 1 or else N.B not in 1 .. I - 1 or else N.C /= 0
                    or else Nodes (N.A).Typ /= Data_Type or else Nodes (N.B).Typ /= Data_Type
                  then
                     return False;
                  end if;
                  Scope (I) := Natural'Max (Scope (N.A), Scope (N.B));
               when Fold_Integers_Op | Fold_Range_Op =>
                  if N.Symbol not in Combiners'Range or else Combiners (N.Symbol) /= Reducer
                    or else N.Typ /= Ledger_Type or else N.A not in 1 .. I - 1
                    or else Nodes (N.A).Typ /= (if N.Kind = Fold_Range_Op then Ledger_Type else Data_Type)
                    or else N.B not in 1 .. I - 1 or else Nodes (N.B).Typ /= Ledger_Type
                  then
                     return False;
                  end if;
                  Scope (I) := Natural'Max (Scope (N.A), Scope (N.B));
                  if N.Kind = Fold_Range_Op then
                     if N.C not in 1 .. I - 1 or else Nodes (N.C).Typ /= Ledger_Type then
                        return False;
                     end if;
                     Scope (I) := Natural'Max (Scope (I), Scope (N.C));
                  elsif N.C /= 0 then
                     return False;
                  end if;
               when Helper_Call =>
                  if N.Symbol not in Calls'Range or else N.A /= 0 or else N.B /= 0 or else N.C /= 0 then
                     return False;
                  end if;
                  declare
                     Site : constant Call_Shape := Calls (N.Symbol);
                  begin
                     if Site.Result_Type /= N.Typ or else Site.Before_First > Site.Last
                       or else Site.Last > Arguments'Last
                     then
                        return False;
                     end if;
                     for Offset in 1 .. Site.Last - Site.Before_First loop
                        declare
                           Actual : constant Positive := Arguments (Site.Before_First + Offset);
                        begin
                           if Actual >= I then
                              return False;
                           end if;
                           Scope (I) := Natural'Max (Scope (I), Scope (Actual));
                        end;
                     end loop;
                  end;
               when Int_Literal | Bool_Literal | Big_Literal | Enum_Literal | Variable =>
                  if N.A /= 0 or else N.B /= 0 or else N.C /= 0 then
                     return False;
                  end if;
                  case N.Kind is
                     when Int_Literal =>
                        if N.Typ /= Int_Type then
                           return False;
                        end if;
                     when Bool_Literal =>
                        if N.Typ /= Bool_Type or else N.Value not in 0 .. 1 then
                           return False;
                        end if;
                     when Big_Literal =>
                        if N.Typ /= Ledger_Type or else N.Symbol not in 1 .. Literal_Count then
                           return False;
                        end if;
                     when Variable =>
                        if N.Symbol not in Symbols'Range or else Symbols (N.Symbol).Typ /= N.Typ then
                           return False;
                        end if;
                        Scope (I) := N.Symbol;
                     when others => null;
                  end case;
               when Neg_Op | Not_Op | Widen_Op | Narrow_Op | Bytes_Length_Op | Ledger_Projection |
                    SHA2_256_Op .. Blake2b_256_Op | Unary_Context_Query | Input_At_Op | Output_At_Op =>
                  if N.A not in 1 .. I - 1 or else N.B /= 0 or else N.C /= 0
                  then
                     return False;
                  end if;
                  declare
                     Operand : constant Scalar_Type := Nodes (N.A).Typ;
                     Typed : constant Boolean :=
                       (case N.Kind is
                           when Neg_Op => N.Typ = Operand and then N.Typ in Int_Type | Ledger_Type,
                           when Not_Op => N.Typ = Bool_Type and then Operand = Bool_Type,
                           when Widen_Op => N.Typ = Ledger_Type and then Operand = Int_Type,
                           when Narrow_Op => N.Typ = Int_Type and then Operand = Ledger_Type,
                           when Bytes_Length_Op => N.Typ = Int_Type and then Operand = Bytes_Type,
                           when Ledger_Projection =>
                             Operand = Projection_Operand (N.Kind) and then N.Typ = Projection_Result (N.Kind),
                           when SHA2_256_Op .. Blake2b_256_Op => N.Typ = Bytes_Type and then Operand = Bytes_Type,
                           when Signed_By_Op | Pays_Own_Value_To_Op => Operand = Bytes_Type,
                           when Before_Deadline_Op | At_Or_After_Op | Withdraws_Exactly_Op | Continues_With_Op => Operand = Ledger_Type,
                           when Certificate_Is_Op .. Purpose_Is_Op | Output_At_Op => Operand = Int_Type,
                           when Consumes_Op | Input_At_Op => Operand = Output_Reference_Type,
                           when others => False);
                  begin
                     if not Typed then
                        return False;
                     end if;
                  end;
                  Scope (I) := Scope (N.A);
               when Mints_Exactly_Op =>
                  if N.A not in 1 .. I - 1 or else N.B not in 1 .. I - 1 or else N.C /= 0
                    or else Nodes (N.A).Typ /= Bytes_Type or else Nodes (N.B).Typ /= Ledger_Type
                  then
                     return False;
                  end if;
                  Scope (I) := Natural'Max (Scope (N.A), Scope (N.B));
               when Seq_Op =>
                  if N.A not in 1 .. I - 1 or else N.B not in 1 .. I - 1 or else N.C /= 0
                    or else N.Typ /= Nodes (N.B).Typ
                  then
                     return False;
                  end if;
                  Scope (I) := Natural'Max (Scope (N.A), Scope (N.B));
               when Verify_Ed25519_Op | Verify_ML_DSA_44_Op | Asset_Quantity_Op =>
                  if N.A not in 1 .. I - 1 or else N.B not in 1 .. I - 1 or else N.C not in 1 .. I - 1
                    or else (if N.Kind = Asset_Quantity_Op then Nodes (N.A).Typ /= Transaction_Output_Type
                             else N.Typ /= Bool_Type or else Nodes (N.A).Typ /= Bytes_Type)
                    or else Nodes (N.B).Typ /= Bytes_Type or else Nodes (N.C).Typ /= Bytes_Type
                  then
                     return False;
                  end if;
                  Scope (I) := Natural'Max (Scope (N.A), Natural'Max (Scope (N.B), Scope (N.C)));
               when If_Op =>
                  if N.A not in 1 .. I - 1 or else N.B not in 1 .. I - 1 or else N.C not in 1 .. I - 1
                    or else Nodes (N.A).Typ /= Bool_Type
                    or else Nodes (N.B).Typ /= N.Typ or else Nodes (N.C).Typ /= N.Typ
                  then
                     return False;
                  end if;
                  Scope (I) := Natural'Max (Scope (N.A), Natural'Max (Scope (N.B), Scope (N.C)));
               when others =>
                  if N.A not in 1 .. I - 1 or else N.B not in 1 .. I - 1 or else N.C /= 0
                    or else Nodes (N.A).Typ /= Nodes (N.B).Typ
                  then
                     return False;
                  end if;
                  case N.Kind is
                     when Add_Op | Sub_Op | Mul_Op =>
                        if N.Typ not in Int_Type | Ledger_Type or else Nodes (N.A).Typ /= N.Typ then
                           return False;
                        end if;
                     when Div_Op | Rem_Op =>
                        if N.Typ /= Ledger_Type or else Nodes (N.A).Typ /= Ledger_Type then
                           return False;
                        end if;
                     when And_Then_Op | Or_Else_Op =>
                        if N.Typ /= Bool_Type or else Nodes (N.A).Typ /= Bool_Type then
                           return False;
                        end if;
                     when Eq_Op | Ne_Op =>
                        if N.Typ /= Bool_Type or else Nodes (N.A).Typ in Ledger_View then
                           return False;
                        end if;
                     when Lt_Op | Le_Op | Gt_Op | Ge_Op =>
                        if N.Typ /= Bool_Type or else Nodes (N.A).Typ not in Int_Type | Ledger_Type then
                           return False;
                        end if;
                     when others => null;
                  end case;
                  Scope (I) := Natural'Max (Scope (N.A), Scope (N.B));
            end case;
         end;
      end loop;

      for I in Symbols'Range loop
         declare
            B : constant Binding_Shape := Symbols (I);
         begin
            if B.Typ = Enum_Type and then Enum_Count = 0 then
               return False;
            elsif I <= Parameters then
               if B.Initializer /= 0 then
                  return False;
               end if;
            elsif B.Initializer not in Nodes'Range
              or else Nodes (B.Initializer).Typ /= B.Typ
              or else Scope (B.Initializer) >= I
            then
               return False;
            end if;
         end;
      end loop;
      return True;
   end Well_Formed;
end Compiler.IR.Validation;
