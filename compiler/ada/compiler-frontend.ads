--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Frontend (spec)
--  Abstract: Declares the parser for the supported Ada subset and its source
--    diagnostics.

with Compiler.IR;

package Compiler.Frontend is
   Source_Error : exception;

   --  GNAT checks the Ada legality of this same source snapshot before Parse.
   --  Source_Error reports its source location and the rejected subset feature.
   procedure Parse (Source, Unit_Name : String; P : out Compiler.IR.Program);
end Compiler.Frontend;
