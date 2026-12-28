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
   type Layout_Array is array (Positive range <>) of Layout_Node;
   type Call_Shape is record
      Before_First, Last : Natural;
      Result_Type : Scalar_Type;
   end record;
   type Call_Array is array (Positive range <>) of Call_Shape;
   type Argument_Array is array (Positive range <>) of Positive;
   --  Classify earlier helpers by their exact callback signatures.
   type Helper_Profile is (Other, Reducer, Predicate);
   type Combiner_Array is array (Positive range <>) of Helper_Profile;

   --  The component tree has one record or variant root. Each leading datum
   --  symbol is bound exactly once to a leaf or a variant discriminant.
   function Valid_Layout
     (Layout : Layout_Array; Symbols : Binding_Array; Datum_Fields, Enum_Count : Natural)
      return Boolean
     with Pre => Layout'First = 1 and then Symbols'First = 1,
          Post => (if Valid_Layout'Result and then Layout'Length > 0 then
                     Datum_Fields in 1 .. Symbols'Last and then Layout (1).Parent = 0
                     and then Layout (1).Kind /= Scalar_Field
                     and then (for all I in 2 .. Layout'Last => Layout (I).Parent in 1 .. I - 1));

   --  The literal pool contains either "0" or a possibly negative decimal
   --  without leading zeros. Lowering can embed these digits directly in UPLC.
   function Canonical_Decimal (Text : String) return Boolean
     with Post => (if Canonical_Decimal'Result then Text'Length > 0 and then
                    (for all I in Text'Range => Text (I) in '0' .. '9' or else
                       (I = Text'First and then Text (I) = '-')));

   --  Each context query returns its declared type and is available for this script purpose.
   function Valid_Context_Queries (Nodes : Node_Array; Context : Context_Kind) return Boolean is
     (for all N of Nodes =>
        (if N.Kind in Context_Query then Supports (Context, N.Kind) and then N.Typ = Query_Result (N.Kind)));

   --  Every operand is typed and points strictly backwards. A local's
   --  initializer may only reference parameters and previously bound locals.
   --  A flat record has integer fields. Composite fields have a checked layout.
   --  Every enum literal has a position in the declared enumeration.
   function Well_Formed
     (Nodes : Node_Array; Symbols : Binding_Array; Parameters, Root : Natural;
      Result_Type : Scalar_Type; Literal_Count, Datum_Fields, Enum_Count : Natural := 0;
      Has_Layout : Boolean := False;
      Calls : Call_Array := (1 .. 0 => <>); Arguments : Argument_Array := (1 .. 0 => 1);
      Context : Context_Kind := No_Context; Combiners : Combiner_Array := (1 .. 0 => Other))
      return Boolean
     with Pre => Nodes'First = 1 and then Symbols'First = 1 and then Arguments'First = 1,
          Post => (if Well_Formed'Result then
                     Root in Nodes'Range and then Nodes (Root).Typ = Result_Type
                     and then Parameters <= Symbols'Length and then Datum_Fields <= Parameters
                     and then (if not Has_Layout then (for all I in 1 .. Datum_Fields =>
                        Symbols (I).Typ in Int_Type | Ledger_Type))
                     and then Valid_Context_Queries (Nodes, Context)
                     and then (for all N of Nodes =>
                        (if N.Kind = Enum_Literal then
                           N.Typ = Enum_Type and then N.Value >= 0 and then N.Value < Enum_Count)));
end Compiler.IR.Validation;
