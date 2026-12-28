--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Ledger_Context (spec)
--  Abstract: Declares lowering for the typed queries on a ledger-supplied
--    Plutus V3 script context.

with Compiler.IR;

package Compiler.Ledger_Context is
   subtype Query is IR.Context_Query;
   type Query_Set is array (Query) of Boolean;

   function Query_Name (Kind : Query) return String;

   --  Bind one context Data formal and the queries referenced in Continuation.
   function With_Formal (Context : IR.Context_Kind; Used : Query_Set; Continuation : String; With_Stake : Boolean; Direct : Boolean := False; Spending_Only : Boolean := False; Split_Context : Boolean := False) return String;
end Compiler.Ledger_Context;
