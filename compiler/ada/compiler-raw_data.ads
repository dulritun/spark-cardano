--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Raw_Data (spec)
--  Abstract: Supplies closed UPLC implementations for the public Plutus Data
--    views, sequence and map traversal, and multi-asset lookup.

with Compiler.IR;

package Compiler.Raw_Data is
   function Operation (Kind : IR.Data_Operation) return String;
   --  Closed UPLC term taking the Data list, seed and binary combining closure.
   function Fold_Integers return String;
   --  Visit each ledger integer from First through Last, inclusive.
   function Fold_Range return String;
end Compiler.Raw_Data;
