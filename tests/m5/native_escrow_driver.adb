--  SPDX-License-Identifier: Apache-2.0
--  Unit: Native_Escrow_Driver (body)
--  Abstract: Executes the Ada escrow against synthetic ledger values supplied
--    by the native and UPLC differential suite.

with Ada.Command_Line; use Ada.Command_Line;
with Ada.Text_IO;
with Cardano.Contexts; use Cardano.Contexts;
with Escrow;
with Escrow_Types;

--------------------------
-- Native_Escrow_Driver --
--------------------------
procedure Native_Escrow_Driver is
   use Cardano.Contexts.Model;
   use Integers;
   Buyer    : constant Key_Hash := (others => 1);
   Seller   : constant Key_Hash := (others => 2);
   Contract : constant Key_Hash := (others => 3);
   Deadline : constant Big_Integer := From_String ("1800000000000");
   Datum    : constant Escrow_Types.Escrow_Datum := (Buyer, Seller, Deadline);
   Action   : constant Escrow_Types.Escrow_Action :=
     Escrow_Types.Escrow_Action'Val (Natural'Value (Argument (1)));
   Tx       : Transaction_Info;

   -----------
   -- Bound --
   -----------
   function Bound (Text : String; Unbounded : Bound_Kind) return Time_Bound is
   begin
      if Text = "*" then
         if Unbounded = Negative_Infinity then
            return (Negative_Infinity, True);
         end if;
         return (Positive_Infinity, True);
      end if;
      return (Finite, Text (Text'Last) = 'c',
              Deadline + From_String (Text (Text'First .. Text'Last - 1)));
   end Bound;

   -----------
   -- Value --
   -----------
   function Value (Lovelace, Quantity : Natural) return Asset_Value is
      Result : Asset_Value;
      Token  : constant Asset_Id := ((others => 5), Asset_Names.To_Bounded_String ("x"));
   begin
      Result.Lovelace := To_Big_Integer (Lovelace);
      if Quantity /= 0 then
         Result.Assets.Insert (Token, To_Big_Integer (Quantity));
      end if;
      return Result;
   end Value;

   Ref   : constant Output_Reference := ((others => 7), 0);
   Other : constant Output_Reference := (Ref.Transaction_Id, 1);
   Own   : Transaction_Input := (Ref, ((Script, Contract, No_Stake), Value (10_000_000, 1)));
   Extra : Transaction_Input := (Other, ((Verification_Key, Buyer, No_Stake), Value (4_000_000, 0)));
   Paid  : Transaction_Output :=
     ((Verification_Key, Seller, No_Stake),
      Value (Natural'Value (Argument (6)), Natural'Value (Argument (7))));
begin
   if Argument (2) in "buyer" | "both" then
      Tx.Required_Signers.Append (Buyer);
   end if;
   if Argument (2) in "seller" | "both" then
      Tx.Required_Signers.Append (Seller);
   end if;
   Tx.Lower := Bound (Argument (3), Negative_Infinity);
   Tx.Upper := Bound (Argument (4), Positive_Infinity);
   if Argument (5) = "buyer" then
      Paid.Destination.Hash := Buyer;
   elsif Argument (5) = "staked" then
      Paid.Destination.Stake := (Stake_Key, Buyer);
   elsif Argument (5) = "script" then
      Paid.Destination.Credential := Script;
   end if;
   if Argument (8) in "script-before" | "script-after" then
      Extra.Resolved.Destination := (Script, Contract, No_Stake);
   end if;
   if Argument (8) = "key-own" then
      Own.Resolved.Destination := (Verification_Key, Buyer, No_Stake);
   end if;
   if Argument (8) /= "script-after" then
      Tx.Inputs.Append (Extra);
   end if;
   if Argument (8) /= "missing" then
      Tx.Inputs.Append (Own);
   end if;
   if Argument (8) = "script-after" then
      Tx.Inputs.Append (Extra);
   elsif Argument (8) = "duplicate" then
      Tx.Inputs.Append (Own);
   end if;
   Tx.Outputs.Append (Extra.Resolved);
   Tx.Outputs.Append (Paid);
   Ada.Text_IO.Put_Line (Boolean'Image (Escrow (Datum, Action, For_Spending (Tx, Ref))));
end Native_Escrow_Driver;
