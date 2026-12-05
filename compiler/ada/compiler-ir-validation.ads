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

   --  The literal pool contains either "0" or a possibly negative decimal
   --  without leading zeros. Lowering can embed these digits directly in UPLC.
   function Canonical_Decimal (Text : String) return Boolean
     with Post => (if Canonical_Decimal'Result then Text'Length > 0 and then
                    (for all I in Text'Range => Text (I) in '0' .. '9' or else
                       (I = Text'First and then Text (I) = '-')));

   --  Every operand is typed and points strictly backwards. A local's
   --  initializer may only reference parameters and previously bound locals.
   --  Each record field occupies a leading integer parameter binding.
   --  Every enum literal has a position in the declared enumeration.
   function Well_Formed
     (Nodes : Node_Array; Symbols : Binding_Array; Parameters, Root : Natural;
      Result_Type : Scalar_Type; Literal_Count, Datum_Fields, Enum_Count : Natural := 0)
      return Boolean
     with Pre => Nodes'First = 1 and then Symbols'First = 1,
          Post => (if Well_Formed'Result then
                     Root in Nodes'Range and then Nodes (Root).Typ = Result_Type
                     and then Parameters <= Symbols'Length and then Datum_Fields <= Parameters
                     and then (for all I in 1 .. Datum_Fields =>
                        Symbols (I).Typ in Int_Type | Ledger_Type)
                     and then (for all N of Nodes =>
                        (if N.Kind = Enum_Literal then
                           N.Typ = Enum_Type and then N.Value >= 0 and then N.Value < Enum_Count)));
end Compiler.IR.Validation;
