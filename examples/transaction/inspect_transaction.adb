--  SPDX-License-Identifier: Apache-2.0
--  Unit: Inspect_Transaction (body)
--  Abstract: Require the deployment's signer, compare the purpose to the
--    raw redeemer, and check the structural kinds of all Conway TxInfo fields.

with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;
with Cardano.Contexts;
with Cardano.Data; use type Cardano.Data.Value;
with Cardano.Transactions;

-------------------------
-- Inspect_Transaction --
-------------------------
function Inspect_Transaction
  (Issuer : Cardano.Contexts.Key_Hash; Action : Cardano.Data.Value;
   Ctx : Cardano.Transactions.Transaction_Context) return Boolean
  with SPARK_Mode
is
begin
   return Cardano.Data.Kind (Action) = 3
     and then Action = Cardano.Transactions.Redeemer (Ctx)
     and then Cardano.Data.As_Integer (Action) = Cardano.Data.Tag (Cardano.Transactions.Script_Info (Ctx))
     and then Cardano.Data.Contains (Cardano.Transactions.Required_Signers (Ctx), Cardano.Data.Bytes_Data (Issuer))
     and then Cardano.Data.Count (Cardano.Transactions.Inputs (Ctx)) > 0
     and then Cardano.Data.Kind (Cardano.Transactions.Reference_Inputs (Ctx)) = 2
     and then Cardano.Data.Count (Cardano.Transactions.Outputs (Ctx)) > 0
     and then Cardano.Data.As_Integer (Cardano.Transactions.Fee (Ctx)) >= 0
     and then Cardano.Data.Kind (Cardano.Transactions.Mint (Ctx)) = 1
     and then Cardano.Data.Kind (Cardano.Transactions.Certificates (Ctx)) = 2
     and then Cardano.Data.Kind (Cardano.Transactions.Withdrawals (Ctx)) = 1
     and then Cardano.Data.Tag (Cardano.Transactions.Valid_Range (Ctx)) = 0
     and then Cardano.Data.Kind (Cardano.Transactions.Redeemers (Ctx)) = 1
     and then Cardano.Data.Kind (Cardano.Transactions.Datums (Ctx)) = 1
     and then Cardano.Data.Kind (Cardano.Transactions.Transaction_Id (Ctx)) = 4
     and then Cardano.Data.Kind (Cardano.Transactions.Votes (Ctx)) = 1
     and then Cardano.Data.Kind (Cardano.Transactions.Proposals (Ctx)) = 2
     and then Cardano.Data.Kind (Cardano.Transactions.Treasury_Amount (Ctx)) = 0
     and then Cardano.Data.Kind (Cardano.Transactions.Treasury_Donation (Ctx)) = 0;
end Inspect_Transaction;
