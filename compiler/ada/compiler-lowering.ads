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
   --  Split_Context is the internal raw policy calling convention. The
   --  wrapper checks the outer constructor and supplies its three Data fields.
   function Render_Term
     (P : Compiler.IR.Program; Output_References_Checked : Boolean := False;
      Direct_Bool_Case : Boolean := False; Spending_Only : Boolean := False; Split_Context : Boolean := False) return String;
   function Render (P : Compiler.IR.Program) return String;
end Compiler.Lowering;
