--  SPDX-License-Identifier: Apache-2.0
--  Unit: LMS_Native (body)
--  Abstract: Reads space-separated hex keys, messages and signatures and
--    writes one decimal leaf index or -1 for each input line.

with Ada.Strings.Fixed;
with Ada.Text_IO; use Ada.Text_IO;
with Interfaces;
with Cardano.Crypto; use Cardano.Crypto;

----------------
-- LMS_Native --
----------------
procedure LMS_Native is
   ------------
   -- Decode --
   ------------
   function Decode (Text : String) return Bytes is
      --  Exercise array bounds other than one, including empty messages.
      Value : Bytes (7 .. 6 + Text'Length / 2);
      Pos   : Positive := Text'First;
   begin
      if Text'Length mod 2 /= 0 then
         raise Constraint_Error with "odd hex field length";
      end if;
      for B of Value loop
         B := Interfaces.Unsigned_8'Value ("16#" & Text (Pos .. Pos + 1) & "#");
         Pos := Pos + 2;
      end loop;
      return Value;
   end Decode;
begin
   while not End_Of_File loop
      declare
         Line    : constant String := Get_Line;
         First   : constant Positive := Ada.Strings.Fixed.Index (Line, " ");
         Second  : constant Positive :=
           Ada.Strings.Fixed.Index (Line (First + 1 .. Line'Last), " ");
         Verdict : constant Integer := Verify_LMS
           (Decode (Line (Line'First .. First - 1)),
            Decode (Line (First + 1 .. Second - 1)),
            Decode (Line (Second + 1 .. Line'Last)));
      begin
         Put_Line (Ada.Strings.Fixed.Trim (Verdict'Image, Ada.Strings.Both));
      end;
   end loop;
end LMS_Native;
