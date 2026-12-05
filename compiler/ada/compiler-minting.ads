--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Minting (spec)
--  Abstract: Emits a Plutus V3 wrapper for a typed Ada minting entry with deployment
--    parameters either specialized as constants or exposed as Plutus Data.

with Compiler.IR;

package Compiler.Minting is
   type Parameter_Form is (Inline_Bytes, Plutus_Data);
   function Render
     (P : IR.Program; Parameters : IR.Literal_Vectors.Vector;
      Form : Parameter_Form := Inline_Bytes; Allow_Unapplied : Boolean := False) return String;
end Compiler.Minting;
