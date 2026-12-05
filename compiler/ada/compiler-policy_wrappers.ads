--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Policy_Wrappers (spec)
--  Abstract: Emits a Plutus V3 wrapper for a typed redeemer-only Ada entry with deployment
--    parameters either specialized as constants or exposed as Plutus Data.

with Compiler.IR;

package Compiler.Policy_Wrappers is
   type Parameter_Form is (Inline_Bytes, Plutus_Data);
   function Render
     (P : IR.Program; Target : IR.Policy_Context_Kind; Parameters : IR.Literal_Vectors.Vector;
      Form : Parameter_Form := Inline_Bytes; Allow_Unapplied : Boolean := False) return String;
end Compiler.Policy_Wrappers;
