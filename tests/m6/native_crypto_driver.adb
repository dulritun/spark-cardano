--  SPDX-License-Identifier: Apache-2.0
--  Unit: Native_Crypto_Driver (body)
--  Abstract: Execute public hash and signature checks against native libsodium.

with Ada.Command_Line; use Ada.Command_Line;
with Ada.Text_IO;
with Interfaces;
with Cardano.Contexts; use Cardano.Contexts;
with Cardano.Crypto;

--------------------------
-- Native_Crypto_Driver --
--------------------------
procedure Native_Crypto_Driver is
   ---------
   -- Hex --
   ---------
   function Hex (Input : String) return Bytes is
      Result : Bytes (1 .. Input'Length / 2);
   begin
      for I in Result'Range loop
         Result (I) := Interfaces.Unsigned_8'Value ("16#" & Input (I * 2 - 1 .. I * 2) & "#");
      end loop;
      return Result;
   end Hex;
   Message : constant Bytes := Hex (Argument (2));
   OK : Boolean;
begin
   if Argument (1) = "Check_Signature" then
      OK := Cardano.Crypto.Verify_Ed25519 (Hex (Argument (3)), Message, Hex (Argument (4)));
   elsif Argument (1) = "Match_SHA2_256" then
      OK := Hex (Argument (3)) = Cardano.Crypto.SHA2_256 (Message);
   elsif Argument (1) = "Match_Blake2b_224" then
      OK := Hex (Argument (3)) = Cardano.Crypto.Blake2b_224 (Message);
   elsif Argument (1) = "Match_Blake2b_256" then
      OK := Hex (Argument (3)) = Cardano.Crypto.Blake2b_256 (Message);
   else
      raise Constraint_Error;
   end if;
   Ada.Text_IO.Put_Line (Boolean'Image (OK));
end Native_Crypto_Driver;
