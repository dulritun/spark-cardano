--  SPDX-License-Identifier: Apache-2.0
--  Unit: Cardano.Transactions (body)
--  Abstract: Reads the same canonical raw context in native Ada that the
--    ledger supplies to the serialized Plutus V3 script.

with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;

package body Cardano.Transactions with SPARK_Mode => Off is
   type Counts is array (Natural range <>) of Natural;

   --------------------
   -- Reference_View --
   --------------------
   function Reference_View (Ref : Contexts.Model.Output_Reference) return Output_Reference is
     ((Transaction_Id => Ref.Transaction_Id, Index => Ref.Index));

   -------------------
   -- Own_Reference --
   -------------------
   function Own_Reference (Ctx : Contexts.Spending_Context) return Output_Reference is
     (Reference_View (Contexts.Model.Own_Reference (Ctx)));

   ------------------
   -- Address_View --
   ------------------
   function Address_View (Item : Contexts.Model.Address) return Payment_Address is
      use Contexts.Model;
      Script_Payment : constant Boolean := Item.Credential = Script;
      use type Ada.Numerics.Big_Numbers.Big_Integers.Big_Integer;
   begin
      case Item.Stake.Kind is
         when Stake_Key | Stake_Script =>
            return (Has_Stake_Credential => True, Is_Script => Script_Payment,
                    Payment_Hash => Item.Hash, Has_Stake_Reference => True,
                    Stake_Is_Pointer => False, Stake_Is_Script => Item.Stake.Kind = Stake_Script,
                    Stake_Hash => Item.Stake.Hash);
         when Absent | Stake_Pointer =>
            if Item.Stake.Kind = Stake_Pointer and then
              (Item.Stake.Slot < 0 or else Item.Stake.Transaction < 0 or else Item.Stake.Certificate < 0)
            then
               raise Constraint_Error with "negative stake pointer component";
            end if;
            if Item.Stake.Kind = Stake_Pointer then
               return (Has_Stake_Credential => False, Stake_Is_Pointer => True,
                       Is_Script => Script_Payment, Payment_Hash => Item.Hash,
                       Has_Stake_Reference => True, Stake_Slot => Item.Stake.Slot,
                       Stake_Transaction_Index => Item.Stake.Transaction,
                       Stake_Certificate_Index => Item.Stake.Certificate);
            end if;
            return (Has_Stake_Credential => False, Is_Script => Script_Payment,
                    Payment_Hash => Item.Hash, Has_Stake_Reference => False,
                    Stake_Is_Pointer => False);
      end case;
   end Address_View;

   -----------------
   -- Output_View --
   -----------------
   function Output_View (Item : Contexts.Model.Transaction_Output) return Transaction_Output is
   begin
      if Item.Value.Lovelace < 0 then
         raise Constraint_Error with "transaction output contains negative lovelace";
      end if;
      return (Address  => Address_View (Item.Destination),
              Lovelace => Item.Value.Lovelace,
              Assets   => (Tokens => Item.Value.Assets));
   end Output_View;

   ----------------
   -- Input_View --
   ----------------
   function Input_View (Item : Contexts.Model.Transaction_Input) return Transaction_Input is
     ((Reference => Reference_View (Item.Reference), Resolved => Output_View (Item.Resolved)));

   --------------
   -- Input_At --
   --------------
   function Input_At (Ctx : Contexts.Spending_Context; Ref : Output_Reference) return Transaction_Input is
     (Input_View (Contexts.Model.Input_At (Ctx, (Ref.Transaction_Id, Ref.Index))));

   --------------
   -- Input_At --
   --------------
   function Input_At (Ctx : Contexts.Minting_Context; Ref : Output_Reference) return Transaction_Input is
     (Input_View (Contexts.Model.Input_At (Ctx, (Ref.Transaction_Id, Ref.Index))));

   ---------------
   -- Output_At --
   ---------------
   function Output_At (Ctx : Contexts.Spending_Context; Index : Integer) return Transaction_Output is
     (Output_View (Contexts.Model.Output_At (Ctx, Index)));

   ---------------
   -- Output_At --
   ---------------
   function Output_At (Ctx : Contexts.Minting_Context; Index : Integer) return Transaction_Output is
     (Output_View (Contexts.Model.Output_At (Ctx, Index)));

   --------------------
   -- Asset_Quantity --
   --------------------
   function Asset_Quantity (Output : Transaction_Output; Policy : Contexts.Key_Hash; Name : Contexts.Bytes)
     return Valid_Big_Integer
   is
      package M renames Contexts.Model;
      Key : M.Asset_Id := (Policy, M.Asset_Names.Null_Bounded_String);
      Position : M.Tokens.Cursor;
   begin
      if Name'Length > 32 then
         raise Constraint_Error with "asset name exceeds 32 bytes";
      end if;
      for Octet of Name loop
         M.Asset_Names.Append (Key.Name, Character'Val (Octet));
      end loop;
      Position := Output.Assets.Tokens.Find (Key);
      if not M.Tokens.Has_Element (Position) then
         return 0;
      end if;
      declare
         Quantity : constant Valid_Big_Integer := M.Tokens.Element (Position);
      begin
         if Quantity < 0 then
            raise Constraint_Error with "negative native asset quantity on transaction output";
         end if;
         return Quantity;
      end;
   end Asset_Quantity;

   --------------
   -- Consumes --
   --------------
   function Consumes (Ctx : Contexts.Minting_Context; Ref : Output_Reference)
     return Boolean is
     (Contexts.Model.Consumes (Ctx, (Ref.Transaction_Id, Ref.Index)));

   -----------
   -- Shape --
   -----------
   function Shape (Item : Data.Value; Tag, Fields : Natural) return Boolean is
     (Data.Kind (Item) = 0 and then Data.Tag (Item) = To_Big_Integer (Tag) and then Data.Count (Item) = Fields);

   -------------
   -- Variant --
   -------------
   function Variant (Item : Data.Value; Sizes : Counts) return Boolean is
   begin
      for Tag in Sizes'Range loop
         if Shape (Item, Tag, Sizes (Tag)) then
            return True;
         end if;
      end loop;
      return False;
   end Variant;

   -----------
   -- Width --
   -----------
   function Width (Item : Data.Value; Size : Positive) return Boolean is
     (Data.Kind (Item) = 4 and then Data.As_Bytes (Item)'Length = Size);

   --------------------
   -- Natural_Amount --
   --------------------
   function Natural_Amount (Item : Data.Value) return Boolean is
     (Data.Kind (Item) = 3 and then Data.As_Integer (Item) >= 0);

   ----------------
   -- Credential --
   ----------------
   function Credential (Item : Data.Value; Script_Only : Boolean) return Boolean is
     ((Shape (Item, 1, 1) or else (not Script_Only and then Shape (Item, 0, 1)))
      and then Width (Data.Element (Item, 0), 28));

   --  Enforce the serialized wrapper's purpose boundary for native callers.
   -----------------------
   -- Supported_Purpose --
   -----------------------
   function Supported_Purpose (Item : Data.Value) return Boolean is
   begin
      if Shape (Item, 0, 1) then
         return Width (Data.Element (Item, 0), 28);
      elsif Shape (Item, 1, 2) then
         declare
            Ref : constant Data.Value := Data.Element (Item, 0);
         begin
            return Shape (Ref, 0, 2) and then Width (Data.Element (Ref, 0), 32)
              and then Natural_Amount (Data.Element (Ref, 1))
              and then Variant (Data.Element (Item, 1), (1, 0));
         end;
      elsif Shape (Item, 2, 1) then
         return Credential (Data.Element (Item, 0), True);
      elsif Shape (Item, 3, 2) then
         return Natural_Amount (Data.Element (Item, 0)) and then
           Variant (Data.Element (Item, 1), (2, 2, 2, 3, 2, 1, 2, 2, 2, 2, 1));
      elsif Shape (Item, 4, 1) then
         declare
            Voter : constant Data.Value := Data.Element (Item, 0);
         begin
            return Variant (Voter, (1, 1)) and then Credential (Data.Element (Voter, 0), True);
         end;
      elsif Shape (Item, 5, 2) then
         declare
            Proposal : constant Data.Value := Data.Element (Item, 1);
         begin
            return Natural_Amount (Data.Element (Item, 0)) and then Shape (Proposal, 0, 3)
              and then Natural_Amount (Data.Element (Proposal, 0)) and then Credential (Data.Element (Proposal, 1), False)
              and then Variant (Data.Element (Proposal, 2), (3, 2, 2, 1, 4, 2, 0));
         end;
      end if;
      return False;
   end Supported_Purpose;

   ---------------
   -- From_Data --
   ---------------
   function From_Data (Context : Data.Value) return Transaction_Context is
   begin
      if not Shape (Context, 0, 3) then
         raise Constraint_Error with "expected a three-field Conway V3 ScriptContext";
      end if;
      declare
         Info : constant Data.Value := Data.Element (Context, 0);
      begin
         if not Shape (Info, 0, 16) then
            raise Constraint_Error with "expected a 16-field Conway V3 TxInfo";
         end if;
         if not Supported_Purpose (Data.Element (Context, 2)) then
            raise Constraint_Error with "invalid executing Conway script purpose";
         end if;
         return (Info, Data.Element (Context, 1), Data.Element (Context, 2));
      end;
   end From_Data;

   ------------
   -- Inputs --
   ------------
   function Inputs (Ctx : Transaction_Context) return Data.Value is
     (Data.Element (Ctx.Tx_Info, 0));

   ----------------------
   -- Reference_Inputs --
   ----------------------
   function Reference_Inputs (Ctx : Transaction_Context) return Data.Value is
     (Data.Element (Ctx.Tx_Info, 1));

   -------------
   -- Outputs --
   -------------
   function Outputs (Ctx : Transaction_Context) return Data.Value is
     (Data.Element (Ctx.Tx_Info, 2));

   ---------
   -- Fee --
   ---------
   function Fee (Ctx : Transaction_Context) return Data.Value is
     (Data.Element (Ctx.Tx_Info, 3));

   ----------
   -- Mint --
   ----------
   function Mint (Ctx : Transaction_Context) return Data.Value is
     (Data.Element (Ctx.Tx_Info, 4));

   ------------------
   -- Certificates --
   ------------------
   function Certificates (Ctx : Transaction_Context) return Data.Value is
     (Data.Element (Ctx.Tx_Info, 5));

   -----------------
   -- Withdrawals --
   -----------------
   function Withdrawals (Ctx : Transaction_Context) return Data.Value is
     (Data.Element (Ctx.Tx_Info, 6));

   -----------------
   -- Valid_Range --
   -----------------
   function Valid_Range (Ctx : Transaction_Context) return Data.Value is
     (Data.Element (Ctx.Tx_Info, 7));

   ----------------------
   -- Required_Signers --
   ----------------------
   function Required_Signers (Ctx : Transaction_Context) return Data.Value is
     (Data.Element (Ctx.Tx_Info, 8));

   ---------------
   -- Redeemers --
   ---------------
   function Redeemers (Ctx : Transaction_Context) return Data.Value is
     (Data.Element (Ctx.Tx_Info, 9));

   ------------
   -- Datums --
   ------------
   function Datums (Ctx : Transaction_Context) return Data.Value is
     (Data.Element (Ctx.Tx_Info, 10));

   --------------------
   -- Transaction_Id --
   --------------------
   function Transaction_Id (Ctx : Transaction_Context) return Data.Value is
     (Data.Element (Ctx.Tx_Info, 11));

   -----------
   -- Votes --
   -----------
   function Votes (Ctx : Transaction_Context) return Data.Value is
     (Data.Element (Ctx.Tx_Info, 12));

   ---------------
   -- Proposals --
   ---------------
   function Proposals (Ctx : Transaction_Context) return Data.Value is
     (Data.Element (Ctx.Tx_Info, 13));

   ---------------------
   -- Treasury_Amount --
   ---------------------
   function Treasury_Amount (Ctx : Transaction_Context) return Data.Value is
     (Data.Element (Ctx.Tx_Info, 14));

   -----------------------
   -- Treasury_Donation --
   -----------------------
   function Treasury_Donation (Ctx : Transaction_Context) return Data.Value is
     (Data.Element (Ctx.Tx_Info, 15));

   --------------
   -- Redeemer --
   --------------
   function Redeemer (Ctx : Transaction_Context) return Data.Value is (Ctx.Action);

   -----------------
   -- Script_Info --
   -----------------
   function Script_Info (Ctx : Transaction_Context) return Data.Value is (Ctx.Purpose);
end Cardano.Transactions;
