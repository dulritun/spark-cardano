--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Composite_Data (spec)
--  Abstract: Builds a UPLC record argument from a validated component layout.

with Compiler.IR;

package Compiler.Composite_Data is
   --  Wrap the body with a strictly checked datum parameter. Each component
   --  binding is a delayed projection, forced when its Ada selection executes.
   function Record_Term (P : IR.Program; Body_Term : String) return String
     with Pre => not P.Layout.Is_Empty;
end Compiler.Composite_Data;
