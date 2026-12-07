--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Minting (body)
--  Abstract: Uses the shared redeemer-only policy renderer for minting.

with Compiler.Policy_Wrappers;

package body Compiler.Minting is
   ------------
   -- Render --
   ------------
   function Render (P : IR.Program; Parameters : IR.Literal_Vectors.Vector) return String is
      Arguments : Policy_Wrappers.Parameter_Vectors.Vector;
   begin
      for Hex of Parameters loop
         Arguments.Append (Policy_Wrappers.Deployment_Argument'(Policy_Wrappers.Byte_String, Hex));
      end loop;
      return Policy_Wrappers.Render (P, IR.Minting, Arguments);
   end Render;
end Compiler.Minting;
