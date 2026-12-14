--  SPDX-License-Identifier: Apache-2.0
--  Unit: Check_Encoding (body)
--  Abstract: Exercises ML-DSA-44 encoding boundaries using synthetic bytes.

with Cardano.ML_DSA_44; use Cardano.ML_DSA_44;
with Interfaces; use Interfaces;

--------------------
-- Check_Encoding --
--------------------
procedure Check_Encoding is
   use type Bytes;
   Key : constant Bytes (9 .. Public_Key_Size + 8) := (others => 0);
   Sig : Bytes (1 .. Signature_Size) := (33 .. 2_336 => 16#55#, others => 0);
   Copy : constant Bytes (7 .. Signature_Size + 6) := Sig;

   --------------------
   -- Check_Response --
   --------------------
   procedure Check_Response (Index, Packed : Natural; Expected : Boolean) is
      Sample : Bytes := Sig;
   begin
      for Bit in 0 .. 17 loop
         declare
            Offset : constant Natural := Index * 18 + Bit;
            Pos : constant Positive := 33 + Offset / 8;
            Mask : constant Unsigned_8 := 2 ** (Offset mod 8);
         begin
            if Packed / (2 ** Bit) mod 2 = 1 then
               Sample (Pos) := Sample (Pos) or Mask;
            else
               Sample (Pos) := Sample (Pos) and not Mask;
            end if;
         end;
      end loop;
      pragma Assert (Encoding_Valid (Key, Sample) = Expected);
   end Check_Response;
begin
   pragma Assert (Encoding_Valid (Key, Copy));
   pragma Assert (not Encoding_Valid (Key (10 .. Key'Last), Sig));
   pragma Assert (not Encoding_Valid (Key & 0, Sig));
   pragma Assert (not Encoding_Valid (Key, Sig (2 .. Sig'Last)));
   pragma Assert (not Encoding_Valid (Key, Sig & 0));
   for Index in 0 .. 1_023 loop
      Check_Response (Index, 78, False);
      Check_Response (Index, 79, True);
      Check_Response (Index, 2 ** 18 - 79, True);
      Check_Response (Index, 2 ** 18 - 78, False);
   end loop;
   Sig (2_417 .. 2_420) := (others => 2);
   Sig (2_337 .. 2_338) := (4, 5);
   pragma Assert (Encoding_Valid (Key, Sig));
   Sig (2_338) := 4;
   pragma Assert (not Encoding_Valid (Key, Sig));
   Sig (2_338) := 3;
   pragma Assert (not Encoding_Valid (Key, Sig));
   Sig (2_417) := 1;
   pragma Assert (Encoding_Valid (Key, Sig));
   Sig (2_419) := 1;
   pragma Assert (not Encoding_Valid (Key, Sig));
   Sig (2_419) := 2;
   Sig (2_420) := 81;
   pragma Assert (not Encoding_Valid (Key, Sig));
   Sig (2_420) := 2;
   Sig (2_416) := 1;
   pragma Assert (not Encoding_Valid (Key, Sig));
end Check_Encoding;
