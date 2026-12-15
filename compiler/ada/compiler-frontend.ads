--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Frontend (spec)
--  Abstract: Declares the parser for the supported Ada subset and its source
--    diagnostics.

with Ada.Strings.Unbounded;
with Compiler.IR;

package Compiler.Frontend is
   Source_Error : exception;

   --  Infer the ledger wrapper and blueprint purpose for a parsed entry.
   subtype Blueprint_Target_Kind is IR.Context_Kind range IR.Spending .. IR.Multi;
   function Blueprint_Target (Kind : IR.Context_Kind) return Blueprint_Target_Kind is
     (case Kind is
         when IR.No_Context      => IR.Spending,
         when IR.Raw_Transaction => IR.Multi,
         when Blueprint_Target_Kind => Kind);

   --  GNAT checks these source snapshots before Parse. An optional library
   --  package can declare byte arrays, records, variants, an enumeration and
   --  pure expression functions shared by the entry. Wire_Schema optionally
   --  receives JSON wire metadata from those same parsed declarations. For a
   --  generic instance, Generic_Source supplies the original template checked
   --  by GNAT alongside the instance and entry.
   procedure Parse
     (Source, Unit_Name : String; P : out Compiler.IR.Program;
      Spec_Source : String := ""; Spec_Unit : String := "";
      Wire_Schema : access Ada.Strings.Unbounded.Unbounded_String := null;
      Generic_Source : String := ""; Generic_Unit : String := ""; Hydra : Boolean := False);
end Compiler.Frontend;
