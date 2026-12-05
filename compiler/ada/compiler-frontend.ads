--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Frontend (spec)
--  Abstract: Declares the parser for the supported Ada subset and its source
--    diagnostics.

with Ada.Strings.Unbounded;
with Compiler.IR;

package Compiler.Frontend is
   Source_Error : exception;

   --  GNAT checks these source snapshots before Parse. An optional library
   --  package can declare byte arrays, records, variants, an enumeration and
   --  pure expression functions shared by the entry. Spending_Schema optionally
   --  receives JSON wire metadata from those same parsed declarations.
   procedure Parse
     (Source, Unit_Name : String; P : out Compiler.IR.Program;
      Spec_Source : String := ""; Spec_Unit : String := "";
      Spending_Schema : access Ada.Strings.Unbounded.Unbounded_String := null);
end Compiler.Frontend;
