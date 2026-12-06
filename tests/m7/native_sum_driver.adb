--  SPDX-License-Identifier: Apache-2.0
--  Unit: Native_Sum_Driver (body)
--  Abstract: Check the integer-list spending example against empty, signed,
--    large and malformed native Plutus Data values.

with Ada.Numerics.Big_Numbers.Big_Integers;
with Cardano.Data;
with Order_Quantities;
with Sum_Quantities;
with Score_Range;
with Claim_Change;

-----------------------
-- Native_Sum_Driver --
-----------------------
procedure Native_Sum_Driver is
   package Big renames Ada.Numerics.Big_Numbers.Big_Integers;
   use type Big.Big_Integer;
   use Cardano.Data;

   Zero : constant Value := Integer_Data (0);
   One  : constant Value := Integer_Data (1);
   Huge : constant Big_Integer := 2 ** 100;
   Long : constant Sequence (1 .. 512) := (others => One);

   ----------------------
   -- Expect_Malformed --
   ----------------------
   procedure Expect_Malformed (Datum, Redeemer : Value) is
   begin
      declare
         Decision : constant Boolean := Sum_Quantities (Datum, Redeemer);
      begin
         raise Program_Error with "malformed input returned " & Decision'Image;
      end;
   exception
      when Constraint_Error => null;
   end Expect_Malformed;
begin
   pragma Assert (Sum_Quantities (Empty_List, Zero));
   pragma Assert (not Sum_Quantities (Empty_List, One));
   pragma Assert (Sum_Quantities (List_Data ((1 => Integer_Data (-3))), Integer_Data (-3)));
   pragma Assert (Sum_Quantities (List_Data ((Integer_Data (Huge), One)), Integer_Data (Huge + 1)));
   pragma Assert (Sum_Quantities (List_Data ((Integer_Data (Huge), Integer_Data (-Huge), One)), One));
   pragma Assert (Sum_Quantities (List_Data (Long), Integer_Data (Big.To_Big_Integer (Long'Length))));
   Expect_Malformed (Empty_Map, Zero);
   Expect_Malformed (Zero, Zero);
   Expect_Malformed (Empty_List, Empty_Map);
   Expect_Malformed (Make_Constructor (0, Empty_List), Zero);
   Expect_Malformed (List_Data ((One, Empty_List, Integer_Data (-1))), Zero);
   pragma Assert (Order_Quantities (Empty_List, Integer_Data (2)));
   pragma Assert (Order_Quantities (List_Data ((One, Integer_Data (2), Integer_Data (-3))), Integer_Data (66)));
   pragma Assert (Order_Quantities (List_Data ((Integer_Data (-3), Integer_Data (2), One)), Integer_Data (34)));
   pragma Assert (not Order_Quantities (List_Data ((One, Integer_Data (2), Integer_Data (-3))), Integer_Data (34)));
   pragma Assert (Order_Quantities (List_Data ((Integer_Data (Huge), One)), Integer_Data (19 + 3 * Huge)));
   pragma Assert (Score_Range (List_Data ((One, Zero)), Integer_Data (2)));
   pragma Assert (Score_Range (List_Data ((Integer_Data (-1), One)), Integer_Data (46)));
   pragma Assert (Score_Range (List_Data ((Integer_Data (Huge), Integer_Data (Huge))), Integer_Data (6 + Huge)));
   pragma Assert (not Score_Range (List_Data ((Zero, Integer_Data (64))), Zero));
   pragma Assert (not Claim_Change ((Active => False), 1));
   pragma Assert (not Claim_Change ((Active => True, Change => (Present => False)), 1));
   pragma Assert (Claim_Change ((Active => True, Change => (True, Huge)), Huge));
   pragma Assert (not Claim_Change ((Active => True, Change => (True, Huge)), 0));
   pragma Assert (not Claim_Change ((Active => True, Change => (True, -1)), -1));
end Native_Sum_Driver;
