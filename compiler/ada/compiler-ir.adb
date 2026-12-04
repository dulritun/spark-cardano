--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.IR (body)
--  Abstract: Passes a program's expression nodes and bindings to the SPARK
--    validator.

with Compiler.IR.Validation;

package body Compiler.IR is
   -----------
   -- Valid --
   -----------
   function Valid (P : Program) return Boolean is
      Nodes   : Validation.Node_Array (1 .. P.Nodes.Last_Index);
      Symbols : Validation.Binding_Array (1 .. P.Symbols.Last_Index);
   begin
      for Literal of P.Literals loop
         if not Validation.Canonical_Decimal (Ada.Strings.Unbounded.To_String (Literal)) then
            return False;
         end if;
      end loop;
      for I in Nodes'Range loop
         Nodes (I) := P.Nodes (I);
      end loop;
      for I in Symbols'Range loop
         Symbols (I) := (Typ => P.Symbols (I).Typ, Initializer => P.Symbols (I).Initializer);
      end loop;
      return Validation.Well_Formed
        (Nodes, Symbols, P.Parameters, P.Root, P.Result_Type, P.Literals.Last_Index,
         P.Datum_Fields, P.Enum_Count);
   end Valid;
end Compiler.IR;
