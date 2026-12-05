--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Spending_Context (spec)
--  Abstract: Declares lowering for the typed queries on a ledger-supplied
--    Plutus V3 spending context.

with Compiler.IR;

package Compiler.Spending_Context is
   subtype Query is IR.Context_Query;
   type Query_Set is array (Query) of Boolean;

   function Query_Name (Kind : Query) return String;

   --  Bind one context Data formal and the queries referenced in Continuation.
   function With_Formal (Used : Query_Set; Continuation : String) return String;
end Compiler.Spending_Context;
