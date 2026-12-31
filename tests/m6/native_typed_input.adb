--  SPDX-License-Identifier: Apache-2.0
--  Unit: Native_Typed_Input (body)
--  Abstract: Checks selection, address and lovelace in the native transaction
--    model, including the boundary against a richer sibling.

with Ada.Numerics.Big_Numbers.Big_Integers; use Ada.Numerics.Big_Numbers.Big_Integers;
with Cardano.Contexts;
with Cardano.Transactions;
with Minimum_Input;

------------------------
-- Native_Typed_Input --
------------------------
procedure Native_Typed_Input is
   package C renames Cardano.Contexts;
   package M renames Cardano.Contexts.Model;
   package T renames Cardano.Transactions;
   use type C.Bytes;
   use type T.Output_Reference;
   Own : constant M.Output_Reference := (Transaction_Id => (others => 4), Index => 1);
   Selected : constant T.Output_Reference := (Own.Transaction_Id, Own.Index);
   Script_Key : constant C.Key_Hash := (others => 7);
   Wallet_Key : constant C.Key_Hash := (others => 8);
   Info : M.Transaction_Info;

   ---------
   -- Add --
   ---------
   procedure Add
     (Ref : M.Output_Reference; Amount : Valid_Big_Integer;
      Credential : M.Payment_Credential; Hash : C.Key_Hash)
   is
      Tx_In : M.Transaction_Input;
   begin
      Tx_In.Reference := Ref;
      Tx_In.Resolved.Destination := (Credential, Hash, M.No_Stake);
      Tx_In.Resolved.Value.Lovelace := Amount;
      Info.Inputs.Append (Tx_In);
   end Add;

   -------------------------
   -- Expect_Lookup_Error --
   -------------------------
   procedure Expect_Lookup_Error is
   begin
      declare
         Input : constant T.Transaction_Input := T.Input_At (M.For_Minting (Info, Script_Key), Selected);
         pragma Unreferenced (Input);
      begin
         raise Program_Error with "expected an invalid ordinary-input lookup to fail";
      end;
   exception
      when Constraint_Error => null;
   end Expect_Lookup_Error;
begin
   Add ((Own.Transaction_Id, 0), 9_000_000, M.Verification_Key, Wallet_Key);
   Add (((others => 3), Own.Index), 8_000_000, M.Script, Wallet_Key);
   Expect_Lookup_Error;
   Add (Own, 4_999_999, M.Script, Script_Key);
   declare
      Ctx : constant C.Spending_Context := M.For_Spending (Info, Own);
      Input : constant T.Transaction_Input := T.Input_At (Ctx, T.Own_Reference (Ctx));
      Sibling : constant T.Transaction_Input :=
        T.Input_At (M.For_Minting (Info, Script_Key), (Own.Transaction_Id, 0));
   begin
      pragma Assert (Input.Reference = Selected);
      pragma Assert (Input.Resolved.Address.Is_Script and then Input.Resolved.Address.Payment_Hash = Script_Key);
      pragma Assert (Input.Resolved.Lovelace = 4_999_999);
      pragma Assert (not Sibling.Resolved.Address.Is_Script and then Sibling.Resolved.Address.Payment_Hash = Wallet_Key);
      pragma Assert (not Minimum_Input (0, 0, Ctx));
   end;
   Info.Inputs.Delete_Last;
   Add (Own, 5_000_000, M.Script, Script_Key);
   pragma Assert (Minimum_Input (0, 0, M.For_Spending (Info, Own)));
   pragma Assert (not Minimum_Input (0, 1, M.For_Spending (Info, Own)));
   Info.Inputs.Delete_Last;
   Add (Own, 2 ** 80, M.Script, Script_Key);
   pragma Assert (T.Input_At (M.For_Spending (Info, Own), Selected).Resolved.Lovelace = 2 ** 80);
   Info.Inputs.Delete_Last;
   Add (Own, 5_000_000, M.Verification_Key, Wallet_Key);
   pragma Assert (not Minimum_Input (0, 0, M.For_Spending (Info, Own)));
   Add (Own, 5_000_000, M.Script, Script_Key);
   Expect_Lookup_Error;
end Native_Typed_Input;
