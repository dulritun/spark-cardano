--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Minting (body)
--  Abstract: Uses the shared redeemer-only policy renderer for minting.

with Compiler.Policy_Wrappers;

package body Compiler.Minting is
   ------------
   -- Render --
   ------------
   function Render (P : IR.Program; Parameters : IR.Literal_Vectors.Vector) return String is
     (Policy_Wrappers.Render (P, IR.Minting, Parameters));
end Compiler.Minting;
