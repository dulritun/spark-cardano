--  SPDX-License-Identifier: Apache-2.0
--  Unit: Native_Counter_Driver (body)
--  Abstract: Exercise native state transitions against script inputs,
--    inline output datums, native assets and duplicate continuations.

with Advance_Counter;
with Cardano.Contexts; use Cardano.Contexts;

---------------------------
-- Native_Counter_Driver --
---------------------------
procedure Native_Counter_Driver is
   use Model;
   Ref : constant Output_Reference := ((others => 1), 0);
   Locked : Transaction_Output := ((Script, (others => 2), No_Stake), (5_000_000, Tokens.Empty_Map));
   Token : constant Asset_Id := ((others => 3), Asset_Names.To_Bounded_String ("state"));
   Tx : Transaction_Info;
begin
   Locked.Value.Assets.Insert (Token, 1);
   Tx.Inputs.Append (Transaction_Input'(Ref, Locked));
   Tx.Outputs.Append (Locked);
   Tx.Inline_Integers.Insert (1, 1);
   pragma Assert (Advance_Counter (0, 1, For_Spending (Tx, Ref)));
   pragma Assert (not Advance_Counter (0, 0, For_Spending (Tx, Ref)));
   Tx.Inline_Integers.Replace (1, 2);
   pragma Assert (not Advance_Counter (0, 1, For_Spending (Tx, Ref)));
   pragma Assert (Advance_Counter (1, 2, For_Spending (Tx, Ref)));
   Tx.Inline_Integers.Replace (1, 3);
   pragma Assert (Advance_Counter (2, 3, For_Spending (Tx, Ref)));
   Tx.Outputs.Append (Locked);
   pragma Assert (not Advance_Counter (2, 3, For_Spending (Tx, Ref)));
   Tx.Outputs.Clear;
   Locked.Value.Assets.Clear;
   Tx.Outputs.Append (Locked);
   pragma Assert (not Advance_Counter (2, 3, For_Spending (Tx, Ref)));
   pragma Assert (Advance_Counter (3, 0, For_Spending (Tx, Ref)));
end Native_Counter_Driver;
