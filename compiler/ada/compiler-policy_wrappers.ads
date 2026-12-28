--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Policy_Wrappers (spec)
--  Abstract: Emits a Plutus V3 wrapper for a typed redeemer-only Ada entry with deployment
--    parameters either specialized as constants or exposed as Plutus Data.

with Ada.Containers.Vectors;
with Ada.Strings.Unbounded;
with Compiler.IR;

package Compiler.Policy_Wrappers is
   type Parameter_Form is (Inline_Bytes, Plutus_Data);
   type Argument_Kind is (Byte_String, Output_Reference);
   type Deployment_Argument is record
      Kind : Argument_Kind;
      Text : Ada.Strings.Unbounded.Unbounded_String;
   end record;
   package Parameter_Vectors is new Ada.Containers.Vectors (Positive, Deployment_Argument);

   function Render
     (P : IR.Program; Target : IR.Policy_Context_Kind; Parameters : Parameter_Vectors.Vector;
      Form : Parameter_Form := Inline_Bytes; Allow_Unapplied : Boolean := False; Direct_Bool_Case : Boolean := False; Spending_Only : Boolean := False) return String;
end Compiler.Policy_Wrappers;
