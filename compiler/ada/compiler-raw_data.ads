--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Raw_Data (spec)
--  Abstract: Supplies closed UPLC implementations for the public Plutus Data
--    views, sequence and map traversal, and multi-asset lookup.

with Ada.Strings.Unbounded;
with Compiler.IR;

package Compiler.Raw_Data is
   --  Select one element from an unpacked builtin list by its zero-based index.
   --  A map projection receives the selected pair. Negative or absent indices fail.
   function Indexed_Element (List, Index : String; Projection : String := "") return String;

   --  Insert the source expression once between these fragments.
   type Projection is record
      Prefix, Suffix : Ada.Strings.Unbounded.Unbounded_String;
   end record;
   function Projection_At (Kind : IR.Data_Operation; Index : Natural) return Projection;
   function Search (Unique, Direct : Boolean) return String;
   function Operation (Kind : IR.Data_Operation; Direct : Boolean := False) return String;
   --  Closed UPLC term taking the Data list, seed and binary combining closure.
   function Fold_Integers return String;
   --  Visit each ledger integer from First through Last, inclusive.
   function Fold_Range return String;
end Compiler.Raw_Data;
