--  SPDX-License-Identifier: Apache-2.0
--  Unit: Ticket_Terms (spec)
--  Abstract: Defines the recipient and native asset specified by a ticket
--    payout datum. This example uses six-byte ticket names.

with Cardano.Contexts;

package Ticket_Terms with SPARK_Mode is
   subtype Ticket_Name is Cardano.Contexts.Bytes (1 .. 6);

   type Ticket_Datum is record
      Payee, Policy : Cardano.Contexts.Key_Hash;
      Name          : Ticket_Name;
   end record;
end Ticket_Terms;
