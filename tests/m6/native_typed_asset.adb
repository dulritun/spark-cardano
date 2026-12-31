--  SPDX-License-Identifier: Apache-2.0
--  Unit: Native_Typed_Asset (body)
--  Abstract: Checks exact policy and byte-name lookup on native spending and
--    minting views of both resolved inputs and newly created outputs.

with Ada.Numerics.Big_Numbers.Big_Integers; use Ada.Numerics.Big_Numbers.Big_Integers;
with Cardano.Contexts;
with Cardano.Transactions;
with Ticket_Payout;
with Ticket_Terms;

------------------------
-- Native_Typed_Asset --
------------------------
procedure Native_Typed_Asset is
   package C renames Cardano.Contexts;
   package M renames Cardano.Contexts.Model;
   package T renames Cardano.Transactions;

   Policy : constant C.Key_Hash := (others => 1);
   Other  : constant C.Key_Hash := (others => 2);
   --  A non-one lower bound exercises conversion by byte rather than array index.
   Binary : constant C.Bytes (3 .. 4) := (16#00#, 16#FF#);
   Empty  : constant C.Bytes (1 .. 0) := (others => 0);
   Long   : constant C.Bytes (1 .. 32) := (others => 16#80#);
   Huge   : constant Valid_Big_Integer := 2 ** 100;
   Ref    : constant T.Output_Reference := (Transaction_Id => (others => 3), Index => 0);
   Info   : M.Transaction_Info;
   Input  : M.Transaction_Input;
   Payout : M.Transaction_Output;

   ------------------
   -- Check_Errors --
   ------------------
   procedure Check_Errors (Output : T.Transaction_Output; Id, Name : C.Bytes) is
   begin
      declare
         Quantity : constant Valid_Big_Integer := T.Asset_Quantity (Output, Id, Name);
         pragma Unreferenced (Quantity);
      begin
         raise Program_Error with "expected malformed asset lookup to raise Constraint_Error";
      end;
   exception
      when Constraint_Error => null;
   end Check_Errors;

   ------------------
   -- Check_Payout --
   ------------------
   procedure Check_Payout (Output : T.Transaction_Output) is
   begin
      pragma Assert (T.Asset_Quantity (Output, Policy, Empty) = 1);
      pragma Assert (T.Asset_Quantity (Output, Policy, Binary) = Huge);
      pragma Assert (T.Asset_Quantity (Output, Policy, Long) = 32);
      pragma Assert (T.Asset_Quantity (Output, Other, Empty) = 7);
      pragma Assert (T.Asset_Quantity (Output, Other, Binary) = 0);
      pragma Assert (T.Asset_Quantity (Output, (1 .. 28 => 3), Empty) = 0);
      Check_Errors (Output, Policy, (1 .. 33 => 0));
      Check_Errors (Output, (1 .. 27 => 1), Empty);
      Check_Errors (Output, (1 .. 29 => 1), Empty);
      Check_Errors (Output, Policy, (1 => 42));
   end Check_Payout;
begin
   Payout.Destination := (M.Verification_Key, Other, M.No_Stake);
   Payout.Value.Lovelace := 5_000_000;
   Payout.Value.Assets.Insert ((Policy, M.Asset_Names.Null_Bounded_String), 1);
   Payout.Value.Assets.Insert ((Other, M.Asset_Names.Null_Bounded_String), 7);
   Payout.Value.Assets.Insert ((Policy, M.Asset_Names.To_Bounded_String (Character'Val (0) & Character'Val (255))), Huge);
   Payout.Value.Assets.Insert ((Policy, M.Asset_Names.To_Bounded_String ((1 .. 32 => Character'Val (128)))), 32);
   Payout.Value.Assets.Insert ((Policy, M.Asset_Names.To_Bounded_String ("*")), -1);
   Payout.Value.Assets.Insert ((Policy, M.Asset_Names.To_Bounded_String ("TICKET")), 1);

   Input.Reference := (Ref.Transaction_Id, Ref.Index);
   Input.Resolved := Payout;
   Input.Resolved.Value.Assets.Replace ((Policy, M.Asset_Names.Null_Bounded_String), 9);
   Info.Inputs.Append (Input);
   Info.Outputs.Append (Input.Resolved);
   Info.Outputs.Append (Payout);
   declare
      Spending : constant C.Spending_Context := M.For_Spending (Info, Input.Reference);
      Minting  : constant C.Minting_Context := M.For_Minting (Info, Other);
      Datum    : constant Ticket_Terms.Ticket_Datum := (Other, Policy, (84, 73, 67, 75, 69, 84));
   begin
      Check_Payout (T.Output_At (Spending, 1));
      Check_Payout (T.Output_At (Minting, 1));
      pragma Assert (T.Asset_Quantity (T.Output_At (Spending, 0), Policy, Empty) = 9);
      pragma Assert (T.Asset_Quantity (T.Input_At (Spending, Ref).Resolved, Policy, Empty) = 9);
      pragma Assert (T.Asset_Quantity (T.Input_At (Minting, Ref).Resolved, Policy, Empty) = 9);
      pragma Assert (Ticket_Payout (Datum, 1, Spending));
      pragma Assert (not Ticket_Payout ((Other, Other, Datum.Name), 1, Spending));
   end;
end Native_Typed_Asset;
