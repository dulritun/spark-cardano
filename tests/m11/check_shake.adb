--  SPDX-License-Identifier: Apache-2.0
--  Unit: Check_SHAKE (body)
--  Abstract: Compares fragmented and contiguous SHAKE streams and emits
--    hexadecimal results for independent verification by hashlib.

with Ada.Text_IO;
with Interfaces; use Interfaces;
with Cardano.Contexts; use Cardano.Contexts;
with Cardano.SHAKE; use Cardano.SHAKE;

-----------------
-- Check_SHAKE --
-----------------
procedure Check_SHAKE is
   Hex : constant String := "0123456789abcdef";
   Message : Bytes (7 .. 519);
   Lengths : constant array (Positive range <>) of Natural :=
     (0, 1, 135, 136, 137, 167, 168, 169, 271, 272, 273, 335, 336, 337, 513);
begin
   for I in Message'Range loop
      Message (I) := Unsigned_8 ((I - Message'First) mod 256);
   end loop;
   for Kind in Algorithm loop
      for Length of Lengths loop
         declare
            Whole, Parts : Stream (Kind);
            Input : Bytes renames Message (7 .. 6 + Length);
            Expected, Actual : Bytes (9 .. 521);
         begin
            Absorb (Whole, Input);
            Squeeze (Whole, Expected);
            for I in Input'Range loop
               Absorb (Parts, Input (I .. I));
            end loop;
            Squeeze (Parts, Actual (9 .. 8));
            pragma Assert (Reading (Parts));
            for I in Actual'Range loop
               Squeeze (Parts, Actual (I .. I));
            end loop;
            pragma Assert (Expected = Actual);
            Ada.Text_IO.Put (Kind'Image & Length'Image & " ");
            for Value of Actual loop
               Ada.Text_IO.Put (Hex (1 + Natural (Value) / 16));
               Ada.Text_IO.Put (Hex (1 + Natural (Value) mod 16));
            end loop;
            Ada.Text_IO.New_Line;
         end;
      end loop;
   end loop;
end Check_SHAKE;
