--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Data_Decoding (spec)
--  Abstract: Provides UPLC terms for checked integer and constructor decoding
--    shared by record datums and Plutus V3 spending contexts.

with Ada.Strings.Unbounded;
with Compiler.IR;

package Compiler.Data_Decoding is
   type Field_Names is array (Positive range <>) of Ada.Strings.Unbounded.Unbounded_String;

   --  Evaluate Continuation only when the Boolean Test succeeds.
   function Require (Test, Continuation : String) return String;

   --  Validate the constructor tag and exact arity. Bind its elements in
   --  order in Continuation. An empty name skips binding that element.
   function Constructor
     (Value, Tag : String; Fields : Field_Names; Continuation : String) return String;

   --  Decode integer Data to Name in Continuation and enforce the Ada
   --  signed 32-bit range when the component has type Integer. Enum_Type
   --  decodes the integer position. The predicate checks its enumeration range.
   function Decode_Integer
     (Data, Name, Continuation : String; Typ : IR.Scalar_Type) return String
     with Pre => Typ in IR.Int_Type | IR.Ledger_Type | IR.Enum_Type;
end Compiler.Data_Decoding;
