--  SPDX-License-Identifier: Apache-2.0
--  Unit: Ticket_Payout (body)
--  Abstract: Requires the selected output to pay the datum's recipient at
--    least five ada and exactly one unit of the specified ticket asset.

with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;
with Cardano.Contexts;
use type Cardano.Contexts.Bytes;
with Cardano.Transactions;
with Ticket_Terms;

-------------------
-- Ticket_Payout --
-------------------
function Ticket_Payout
  (Datum : Ticket_Terms.Ticket_Datum; Redeemer : Integer;
   Ctx : Cardano.Contexts.Spending_Context) return Boolean with SPARK_Mode
is
   Payout : constant Cardano.Transactions.Transaction_Output :=
     Cardano.Transactions.Output_At (Ctx, Redeemer);
begin
   return not Payout.Address.Is_Script
     and then Payout.Address.Payment_Hash = Datum.Payee
     and then Payout.Lovelace >= 5_000_000
     and then Cardano.Transactions.Asset_Quantity (Payout, Datum.Policy, Datum.Name) = 1;
end Ticket_Payout;
