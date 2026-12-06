--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Policy_Wrappers (spec)
--  Abstract: Emits a Plutus V3 wrapper for a typed redeemer-only Ada entry with its deployment
--    parameters applied and the V3 ledger context as its sole argument.

with Compiler.IR;

package Compiler.Policy_Wrappers is
   function Render (P : IR.Program; Target : IR.Policy_Context_Kind; Parameters : IR.Literal_Vectors.Vector) return String;
end Compiler.Policy_Wrappers;
