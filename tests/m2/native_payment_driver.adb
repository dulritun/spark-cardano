--  SPDX-License-Identifier: Apache-2.0
--  Unit: Native_Payment_Driver (body)
--  Abstract: Runs the payment predicate with a native Ada record for comparison with UPLC.

with Ada.Command_Line;
with Ada.Numerics.Big_Numbers.Big_Integers;
with Ada.Text_IO;
with Payment_Matches;
with Payment_Types;

---------------------------
-- Native_Payment_Driver --
---------------------------
procedure Native_Payment_Driver is
   use Ada.Command_Line;
   use Ada.Numerics.Big_Numbers.Big_Integers;
   Datum : constant Payment_Types.Payment_Terms :=
     (Amount_Lovelace => From_String (Argument (1)), Deadline_Ms => From_String (Argument (2)));
begin
   Ada.Text_IO.Put_Line (Boolean'Image (Payment_Matches (Datum, From_String (Argument (3)))));
end Native_Payment_Driver;
