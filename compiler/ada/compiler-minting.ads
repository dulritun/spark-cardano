--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Minting (spec)
--  Abstract: Emits a Plutus V3 wrapper for a typed Ada minting entry with its deployment
--    parameters applied and the V3 ledger context as its sole argument.

with Compiler.IR;

package Compiler.Minting is
   function Render (P : IR.Program; Parameters : IR.Literal_Vectors.Vector) return String;
end Compiler.Minting;
