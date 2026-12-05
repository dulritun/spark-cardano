--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.IR (spec)
--  Abstract: Defines the compiler's intermediate representation (IR), the
--    typed form of an Ada function used to generate Untyped Plutus Core (UPLC).

with Ada.Containers.Vectors;
with Ada.Strings.Unbounded;

package Compiler.IR is
   type Scalar_Type is (Int_Type, Bool_Type, Ledger_Type, Enum_Type);
   type Op_Kind is
     (Int_Literal, Bool_Literal, Big_Literal, Enum_Literal, Variable,
      Add_Op, Sub_Op, Mul_Op, Div_Op, Rem_Op, Neg_Op, Widen_Op, Narrow_Op, Not_Op,
      And_Then_Op, Or_Else_Op, Eq_Op, Ne_Op, Lt_Op, Le_Op, Gt_Op, Ge_Op,
      If_Op);

   --  Operands refer to earlier nodes. Zero denotes an absent operand.
   --  Bool_Literal uses Value 0 or 1. Enum_Literal uses its zero-based
   --  position in the single supported enumeration. Symbol indexes the bindings for
   --  Variable, or the canonical decimal literal pool for Big_Literal.
   type Node is record
      Kind    : Op_Kind;
      Typ     : Scalar_Type;
      A, B, C : Natural := 0;
      Symbol  : Natural := 0;
      Value   : Integer := 0;
   end record;

   --  The dynamic containers hold parser output. Valid passes their plain
   --  node and binding data to the SPARK validator before lowering.
   type Binding is record
      Name        : Ada.Strings.Unbounded.Unbounded_String;
      Typ         : Scalar_Type;
      Initializer : Natural := 0;
   end record;

   package Node_Vectors is new Ada.Containers.Vectors (Positive, Node);
   package Binding_Vectors is new Ada.Containers.Vectors (Positive, Binding);
   package Literal_Vectors is new Ada.Containers.Vectors
     (Positive, Ada.Strings.Unbounded.Unbounded_String, Ada.Strings.Unbounded."=");

   type Program is record
      Nodes       : Node_Vectors.Vector;
      Symbols     : Binding_Vectors.Vector;
      Literals    : Literal_Vectors.Vector;
      Parameters  : Natural := 0;
      --  A record datum occupies the first Datum_Fields parameter bindings
      --  in declaration order. Zero denotes an ordinary scalar signature.
      Datum_Fields : Natural := 0;
      --  Number of literals in the program's enumeration; zero if absent.
      Enum_Count  : Natural := 0;
      Result_Type : Scalar_Type := Int_Type;
      Root        : Natural := 0;
   end record;

   function Valid (P : Program) return Boolean;
end Compiler.IR;
