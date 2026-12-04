--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.IR.Validation (body)
--  Abstract: Checks operand types, node references, binding scope and the
--    result type.

package body Compiler.IR.Validation with SPARK_Mode is
   -----------------
   -- Well_Formed --
   -----------------
   function Well_Formed
     (Nodes : Node_Array; Symbols : Binding_Array; Parameters, Root : Natural;
      Result_Type : Scalar_Type) return Boolean
   is
      --  Highest binding referenced anywhere in a node's expression.
      type Scope_Array is array (Positive range <>) of Natural;
      Scope : Scope_Array (Nodes'Range) := (others => 0);
   begin
      if Root not in Nodes'Range or else Nodes (Root).Typ /= Result_Type
        or else Parameters > Symbols'Length
      then
         return False;
      end if;

      for I in Nodes'Range loop
         declare
            N : constant Node := Nodes (I);
         begin
            if (N.Kind /= Variable and then N.Symbol /= 0)
              or else (N.Kind not in Int_Literal | Bool_Literal and then N.Value /= 0)
            then
               return False;
            end if;
            case N.Kind is
               when Int_Literal | Bool_Literal | Variable =>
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
                     when Variable =>
                        if N.Symbol not in Symbols'Range or else Symbols (N.Symbol).Typ /= N.Typ then
                           return False;
                        end if;
                        Scope (I) := N.Symbol;
                     when others => null;
                  end case;
               when Neg_Op | Not_Op =>
                  if N.A not in 1 .. I - 1 or else N.B /= 0 or else N.C /= 0
                    or else Nodes (N.A).Typ /= N.Typ
                    or else N.Typ /= (if N.Kind = Neg_Op then Int_Type else Bool_Type)
                  then
                     return False;
                  end if;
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
                        if N.Typ /= Int_Type or else Nodes (N.A).Typ /= Int_Type then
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
                        if N.Typ /= Bool_Type or else Nodes (N.A).Typ /= Int_Type then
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
            if I <= Parameters then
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
