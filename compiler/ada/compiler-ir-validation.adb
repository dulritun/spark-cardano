--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.IR.Validation (body)
--  Abstract: Checks operand types, node references, binding scope and the
--    result type.

package body Compiler.IR.Validation with SPARK_Mode is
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
      Result_Type : Scalar_Type; Literal_Count, Datum_Fields, Enum_Count : Natural := 0)
      return Boolean
   is
      --  Highest binding referenced anywhere in a node's expression.
      type Scope_Array is array (Positive range <>) of Natural;
      Scope : Scope_Array (Nodes'Range) := (others => 0);
   begin
      if Root not in Nodes'Range or else Nodes (Root).Typ /= Result_Type
        or else Parameters > Symbols'Length or else Datum_Fields > Parameters
        or else (for some I in 1 .. Datum_Fields =>
                   Symbols (I).Typ not in Int_Type | Ledger_Type)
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
            if (N.Kind not in Variable | Big_Literal and then N.Symbol /= 0)
              or else (N.Kind not in Int_Literal | Bool_Literal | Enum_Literal and then N.Value /= 0)
              or else (N.Typ = Enum_Type and then Enum_Count = 0)
            then
               return False;
            end if;
            case N.Kind is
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
               when Neg_Op | Not_Op | Widen_Op | Narrow_Op =>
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
                           when others => False);
                  begin
                     if not Typed then
                        return False;
                     end if;
                  end;
                  Scope (I) := Scope (N.A);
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
                        if N.Typ /= Bool_Type then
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
