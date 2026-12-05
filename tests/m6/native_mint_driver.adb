--  SPDX-License-Identifier: Apache-2.0
--  Unit: Native_Mint_Driver (body)
--  Abstract: Evaluates the issued-token policy against a typed native mint.

with Ada.Command_Line; use Ada.Command_Line;
with Ada.Text_IO;
with Cardano.Contexts; use Cardano.Contexts;
with Issued_Token;

------------------------
-- Native_Mint_Driver --
------------------------
procedure Native_Mint_Driver is
   use Model;
   Issuer : constant Key_Hash := (others => 1);
   Own    : constant Key_Hash := (others => 3);
   Other  : constant Key_Hash := (others => 4);
   Info   : Transaction_Info;

   ---------
   -- Add --
   ---------
   procedure Add (Policy : Key_Hash; Name : String; Amount : Integer) is
   begin
      Info.Mint.Insert ((Policy, Asset_Names.To_Bounded_String (Name)), Integers.To_Big_Integer (Amount));
   end Add;
begin
   if Argument (3) = "issuer" then
      Info.Required_Signers.Append (Issuer);
   elsif Argument (3) = "other" then
      Info.Required_Signers.Append (Other);
   end if;
   if Argument (4) /= "missing" then
      Add (Own, (if Argument (4) = "wrong" then "tx" else "tk"), Integer'Value (Argument (2)));
   end if;
   if Argument (4) = "extra" then
      Add (Own, "x", 2);
   end if;
   if Argument (4) = "other" or else Argument (4) = "missing" then
      Add (Other, "tk", 1);
   end if;
   Ada.Text_IO.Put_Line (Boolean'Image (Issued_Token
     (Issuer, (16#74#, 16#6B#), Integer'Value (Argument (1)), For_Minting (Info, Own))));
end Native_Mint_Driver;
