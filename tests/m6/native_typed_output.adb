--  SPDX-License-Identifier: Apache-2.0
--  Unit: Native_Typed_Output (body)
--  Abstract: Checks zero-based output selection and payout decisions against
--    the native spending and minting transaction models.

with Ada.Numerics.Big_Numbers.Big_Integers; use Ada.Numerics.Big_Numbers.Big_Integers;
with Cardano.Contexts;
with Cardano.Transactions;
with Minimum_Payout;
with Enterprise_Payout;

-------------------------
-- Native_Typed_Output --
-------------------------
procedure Native_Typed_Output is
   package C renames Cardano.Contexts;
   package M renames Cardano.Contexts.Model;
   package T renames Cardano.Transactions;
   use type C.Bytes;
   use type T.Transaction_Output;
   Payee : constant C.Key_Hash := (others => 1);
   Other : constant C.Key_Hash := (others => 2);
   Own   : constant M.Output_Reference := (Transaction_Id => (others => 3), Index => 0);
   Info  : M.Transaction_Info;

   ----------------
   -- Add_Output --
   ----------------
   procedure Add_Output
     (Amount : Valid_Big_Integer; Kind : M.Payment_Credential; Key : C.Key_Hash; Enterprise : Boolean := True)
   is
      Item : M.Transaction_Output;
   begin
      Item.Destination := (Kind, Key, Enterprise);
      Item.Value.Lovelace := Amount;
      Info.Outputs.Append (Item);
   end Add_Output;

   -------------------------
   -- Expect_Lookup_Error --
   -------------------------
   procedure Expect_Lookup_Error (Index : Integer) is
   begin
      for Minting in Boolean loop
         begin
            declare
               Item : constant T.Transaction_Output :=
                 (if Minting then T.Output_At (M.For_Minting (Info, Payee), Index)
                  else T.Output_At (M.For_Spending (Info, Own), Index));
               pragma Unreferenced (Item);
            begin
               raise Program_Error with "expected invalid output lookup to fail";
            end;
         exception
            when Constraint_Error => null;
         end;
      end loop;
   end Expect_Lookup_Error;

   -------------------------
   -- Expect_Length_Error --
   -------------------------
   procedure Expect_Length_Error (Length : Positive) is
      Datum : constant C.Bytes (1 .. Length) := (others => 1);
   begin
      declare
         Decision : constant Boolean := Minimum_Payout (Datum, 3, M.For_Spending (Info, Own));
         pragma Unreferenced (Decision);
      begin
         raise Program_Error with "expected a malformed payee hash to fail";
      end;
   exception
      when Constraint_Error => null;
   end Expect_Length_Error;
begin
   --  The ordinary input pays the intended recipient, but no output does yet.
   declare
      Input : M.Transaction_Input;
   begin
      Input.Reference := Own;
      Input.Resolved.Destination := (M.Verification_Key, Payee, True);
      Input.Resolved.Value.Lovelace := 7_000_000;
      Info.Inputs.Append (Input);
   end;
   Expect_Lookup_Error (0);
   Add_Output (9_000_000, M.Verification_Key, Other);
   Add_Output (4_999_999, M.Verification_Key, Payee);
   Add_Output (5_000_000, M.Script, Payee);
   Add_Output (5_000_000, M.Verification_Key, Payee, Enterprise => False);
   Add_Output (2 ** 80, M.Verification_Key, Payee);
   Add_Output (-1, M.Verification_Key, Payee);
   declare
      Spending : constant C.Spending_Context := M.For_Spending (Info, Own);
      Minting  : constant C.Minting_Context := M.For_Minting (Info, Payee);
      Payout   : constant T.Transaction_Output := T.Output_At (Spending, 3);
   begin
      pragma Assert (not Minimum_Payout (Payee, 0, Spending));
      pragma Assert (not Minimum_Payout (Payee, 1, Spending));
      pragma Assert (not Minimum_Payout (Payee, 2, Spending));
      pragma Assert (Minimum_Payout (Payee, 3, Spending));
      pragma Assert (Minimum_Payout (Payee, 4, Spending));
      pragma Assert (Payout.Address.Has_Stake_Reference);
      pragma Assert (not Enterprise_Payout (Payee, 3, Spending));
      pragma Assert (Enterprise_Payout (Payee, 4, Spending));
      pragma Assert (not T.Output_At (Minting, 4).Address.Has_Stake_Reference);
      pragma Assert (not T.Input_At (Spending, T.Own_Reference (Spending)).Resolved.Address.Has_Stake_Reference);
      pragma Assert (Payout = T.Output_At (Minting, 3));
      pragma Assert (not Payout.Address.Is_Script and then Payout.Address.Payment_Hash = Payee);
      pragma Assert (Payout.Lovelace = 5_000_000 and then T.Output_At (Minting, 4).Lovelace = 2 ** 80);
   end;
   Expect_Length_Error (27);
   Expect_Length_Error (29);
   Expect_Lookup_Error (-1);
   Expect_Lookup_Error (5);
   Expect_Lookup_Error (6);
   Expect_Lookup_Error (Integer'First);
   Expect_Lookup_Error (Integer'Last);
end Native_Typed_Output;
