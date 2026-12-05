--  SPDX-License-Identifier: Apache-2.0
--  Unit: Native_Action_Driver (body)
--  Abstract: Runs the action predicate with a native Ada enumeration.

with Ada.Command_Line;
with Ada.Text_IO;
with Action_Matches;
with Escrow_Types;

--------------------------
-- Native_Action_Driver --
--------------------------
procedure Native_Action_Driver is
   use Ada.Command_Line;
   Datum  : constant Integer := Integer'Value (Argument (1));
   Action : constant Escrow_Types.Escrow_Action :=
     Escrow_Types.Escrow_Action'Val (Integer'Value (Argument (2)));
begin
   Ada.Text_IO.Put_Line (Boolean'Image (Action_Matches (Datum, Action)));
end Native_Action_Driver;
