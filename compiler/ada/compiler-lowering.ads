--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Lowering (spec)
--  Abstract: Declares UPLC term and program emission for validated compiler
--    IR.

with Compiler.IR;

package Compiler.Lowering is
   --  P has passed Compiler.IR.Valid. A record formal accepts one Plutus Data
   --  constructor. Scalar formals use UPLC scalars, with enumeration positions
   --  supplied as integers and checked even if unused. A declared spending
   --  context follows the redeemer as a V3 ScriptContext Data argument.
   --  A policy wrapper that validates each output reference at deployment
   --  can omit the identical check at the raw function's parameter boundary.
   --  Use direct Boolean case only for UPLC 1.1.0 targets on protocol 11.
   --  The legacy textual target keeps the delayed ifThenElse representation.
   function Render_Term
     (P : Compiler.IR.Program; Output_References_Checked : Boolean := False;
      Direct_Bool_Case : Boolean := False) return String;
   function Render (P : Compiler.IR.Program) return String;
end Compiler.Lowering;
