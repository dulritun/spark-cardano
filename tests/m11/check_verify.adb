--  SPDX-License-Identifier: Apache-2.0
--  Unit: Check_Verify (body)
--  Abstract: Reads hexadecimal key, message and signature lines for native comparison.

with Ada.Real_Time; use Ada.Real_Time;
with Ada.Text_IO; use Ada.Text_IO;
with Interfaces; use Interfaces;
with Cardano.Crypto; use Cardano.Crypto;

------------------
-- Check_Verify --
------------------
procedure Check_Verify is
   ------------
   -- Decode --
   ------------
   function Decode (Line : String) return Bytes is
      Result : Bytes (7 .. 6 + Line'Length / 2);
      Pos : Positive := Line'First;
   begin
      pragma Assert (Line'Length mod 2 = 0);
      for Value of Result loop
         Value := Unsigned_8'Value ("16#" & Line (Pos .. Pos + 1) & "#");
         Pos := Pos + 2;
      end loop;
      return Result;
   end Decode;
begin
   while not End_Of_File loop
      declare
         Key : constant Bytes := Decode (Get_Line);
         Message : constant Bytes := Decode (Get_Line);
         Signature : constant Bytes := Decode (Get_Line);
         Start : constant Time := Clock;
         Result : constant Boolean := Verify_ML_DSA_44 (Key, Message, Signature);
         Elapsed : constant Time_Span := Clock - Start;
         Normalized : constant Bytes (1 .. Message'Length) := Message;
      begin
         pragma Assert (Result = Verify_ML_DSA_44 (Key, Normalized, Signature));
         Put_Line (Result'Image & Duration'Image (To_Duration (Elapsed)));
      end;
   end loop;
end Check_Verify;
