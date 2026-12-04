--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Frontend (spec)
--  Abstract: Declares the parser for the supported Ada subset and its source
--    diagnostics.

with Compiler.IR;

package Compiler.Frontend is
   Source_Error : exception;

   --  GNAT checks these source snapshots before Parse. An optional library
   --  package declares the type and component order of the first record formal.
   procedure Parse
     (Source, Unit_Name : String; P : out Compiler.IR.Program;
      Spec_Source : String := ""; Spec_Unit : String := "");
end Compiler.Frontend;
