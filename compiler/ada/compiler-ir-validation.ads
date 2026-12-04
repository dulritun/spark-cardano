--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.IR.Validation (spec)
--  Abstract: Specifies the well-formedness check for typed IR nodes and
--    bindings.

package Compiler.IR.Validation with SPARK_Mode is
   type Node_Array is array (Positive range <>) of Node;
   type Binding_Shape is record
      Typ         : Scalar_Type;
      Initializer : Natural;
   end record;
   type Binding_Array is array (Positive range <>) of Binding_Shape;

   --  Every operand is typed and points strictly backwards. A local's
   --  initializer may only reference parameters and previously bound locals.
   function Well_Formed
     (Nodes : Node_Array; Symbols : Binding_Array; Parameters, Root : Natural;
      Result_Type : Scalar_Type) return Boolean
     with Pre => Nodes'First = 1 and then Symbols'First = 1,
          Post => (if Well_Formed'Result then
                     Root in Nodes'Range and then Nodes (Root).Typ = Result_Type
                     and then Parameters <= Symbols'Length);
end Compiler.IR.Validation;
