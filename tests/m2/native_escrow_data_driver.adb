--  SPDX-License-Identifier: Apache-2.0
--  Unit: Native_Escrow_Data_Driver (body)
--  Abstract: Runs the escrow-data policy with native byte arrays and discriminated records.

with Ada.Command_Line;
with Ada.Numerics.Big_Numbers.Big_Integers;
with Ada.Text_IO;
with Escrow_Data_Matches;
with Escrow_Data_Types;
with Interfaces;

-------------------------------
-- Native_Escrow_Data_Driver --
-------------------------------
procedure Native_Escrow_Data_Driver is
   use Ada.Command_Line;
   use Ada.Numerics.Big_Numbers.Big_Integers;
   use Escrow_Data_Types;

   ---------------
   -- Read_Hash --
   ---------------
   function Read_Hash (Hex : String) return Key_Hash is
      Hash : Key_Hash;
   begin
      for I in Hash'Range loop
         Hash (I) := Interfaces.Unsigned_8'Value ("16#" & Hex (2 * I - 1 .. 2 * I) & "#");
      end loop;
      return Hash;
   end Read_Hash;

   Minimum : constant Maybe_Amount :=
     (if Argument (5) = "none" then (Present => False)
      else (Present => True, Value => From_String (Argument (5))));
   Terms : constant Action_Terms :=
     (if Argument (4) = "0" then (Kind => Release, Minimum => Minimum)
      else (Kind => Refund));
   D : constant Escrow_Datum :=
     (Buyer => Read_Hash (Argument (1)), Seller => Read_Hash (Argument (2)),
      Deadline => From_String (Argument (3)), Terms => Terms);
   Action : constant Escrow_Action := Escrow_Action'Val (Integer'Value (Argument (6)));
begin
   Ada.Text_IO.Put_Line (Boolean'Image (Escrow_Data_Matches (D, Action)));
end Native_Escrow_Data_Driver;
