--  SPDX-License-Identifier: Apache-2.0
--  Unit: Native_Ledger_Driver (body)
--  Abstract: Run the ledger-integer fixtures against GNAT's arbitrary-precision runtime.

with Ada.Command_Line; use Ada.Command_Line;
with Ada.Numerics.Big_Numbers.Big_Integers; use Ada.Numerics.Big_Numbers.Big_Integers;
with Ada.Text_IO; use Ada.Text_IO;
with Ledger_Due;
with Ledger_Guarded_Quotient;
with Ledger_Increment;
with Ledger_Narrow;
with Ledger_Quotient;
with Ledger_Remainder;
with Ledger_Round_Trip;
with Ledger_Total;

--------------------------
-- Native_Ledger_Driver --
--------------------------
procedure Native_Ledger_Driver is
   Name : constant String := Argument (1);
begin
   if Name = "ledger_quotient" then
      Put_Line (To_String (Ledger_Quotient
        (From_String (Argument (2)), From_String (Argument (3)))));
   elsif Name = "ledger_remainder" then
      Put_Line (To_String (Ledger_Remainder
        (From_String (Argument (2)), From_String (Argument (3)))));
   elsif Name = "ledger_guarded_quotient" then
      Put_Line (Boolean'Image (Ledger_Guarded_Quotient
        (Boolean'Value (Argument (2)), From_String (Argument (3)), From_String (Argument (4)))));
   elsif Name = "ledger_total" then
      Put_Line (To_String (Ledger_Total
        (From_String (Argument (2)), Integer'Value (Argument (3)))));
   elsif Name = "ledger_due" then
      Put_Line (Boolean'Image (Ledger_Due
        (From_String (Argument (2)), From_String (Argument (3)))));
   elsif Name = "ledger_narrow" then
      Put_Line (Integer'Image (Ledger_Narrow
        (From_String (Argument (2)), Boolean'Value (Argument (3)))));
   elsif Name = "ledger_round_trip" then
      Put_Line (Integer'Image (Ledger_Round_Trip (Integer'Value (Argument (2)))));
   elsif Name = "ledger_increment" then
      Put_Line (To_String (Ledger_Increment (Integer'Value (Argument (2)))));
   else
      raise Program_Error with "unknown ledger fixture";
   end if;
end Native_Ledger_Driver;
