--  SPDX-License-Identifier: Apache-2.0
--  Unit: Cardano.Transactions (spec)
--  Abstract: Exposes all immutable Conway V3 TxInfo fields, the redeemer
--    and the executing ScriptInfo as Plutus Data.

with Cardano.Data;

package Cardano.Transactions with SPARK_Mode is
   type Transaction_Context is private;
   function Inputs (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Reference_Inputs (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Outputs (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Fee (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Mint (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Certificates (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Withdrawals (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Valid_Range (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Required_Signers (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Redeemers (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Datums (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Transaction_Id (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Votes (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Proposals (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Treasury_Amount (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Treasury_Donation (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Redeemer (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Script_Info (Ctx : Transaction_Context) return Data.Value with Global => null;

   --  Native execution accepts the three-field V3 context in ledger order.
   function From_Data (Context : Data.Value) return Transaction_Context;
private
   pragma SPARK_Mode (Off);
   type Transaction_Context is record
      Tx_Info, Action, Purpose : Data.Value;
   end record;
end Cardano.Transactions;
