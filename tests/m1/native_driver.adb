--  SPDX-License-Identifier: Apache-2.0
--  Unit: Native_Driver (body)
--  Abstract: Runs fixtures under GNAT for comparison with UPLC results.

with Ada.Command_Line;
with Ada.Text_IO;
with Add_Dozen;
with Add_Zero;
with Compare;
with Credit_Limit;
with Difference;
with Eager_Local;
with Guarded_Local;
with Increment;
with Intermediate;
with Lazy_Predicate;
with Matches;
with Negate;
with Product;
with Product_Chain;
with Product_Expression;
with Static_Min;
with Unequal;

procedure Native_Driver is
   use Ada.Command_Line;
   use Ada.Text_IO;

   Name : constant String := Argument (1);
   function Number (Index : Positive) return Integer is
     (Integer'Value (Argument (Index)));
   function Flag (Index : Positive) return Boolean is
     (Boolean'Value (Argument (Index)));
begin
   pragma Assert (Integer'First = -(2 ** 31) and Integer'Last = 2 ** 31 - 1
                  and Integer'Base'First = Integer'First
                  and Integer'Base'Last = Integer'Last);

   if Name = "increment" then
      Put_Line (Integer'Image (Increment (Number (2))));
   elsif Name = "add_dozen" then
      Put_Line (Integer'Image (Add_Dozen (Number (2))));
   elsif Name = "add_zero" then
      Put_Line (Integer'Image (Add_Zero (Number (2))));
   elsif Name = "credit_limit" then
      Put_Line (Integer'Image (Credit_Limit (Number (2))));
   elsif Name = "compare" then
      Put_Line (Boolean'Image (Compare (Number (2), Number (3), Number (4))));
   elsif Name = "difference" then
      Put_Line (Integer'Image (Difference (Number (2), Number (3))));
   elsif Name = "intermediate" then
      Put_Line (Integer'Image (Intermediate (Number (2))));
   elsif Name = "eager_local" then
      Put_Line (Integer'Image (Eager_Local (Number (2))));
   elsif Name = "lazy_predicate" then
      Put_Line (Boolean'Image (Lazy_Predicate (Flag (2), Flag (3), Number (4))));
   elsif Name = "matches" then
      Put_Line (Boolean'Image (Matches (Flag (2), Number (3), Number (4))));
   elsif Name = "guarded_local" then
      Put_Line (Integer'Image (Guarded_Local (Number (2), Number (3), Flag (4))));
   elsif Name = "static_min" then
      Put_Line (Integer'Image (Static_Min));
   elsif Name = "unequal" then
      Put_Line (Boolean'Image (Unequal (Flag (2), Number (3))));
   elsif Name = "product" then
      Put_Line (Integer'Image (Product (Number (2), Number (3))));
   elsif Name = "product_chain" then
      Put_Line (Integer'Image (Product_Chain (Number (2), Number (3), Number (4))));
   elsif Name = "product_expression" then
      Put_Line (Integer'Image (Product_Expression (Number (2), Number (3), Number (4))));
   elsif Name = "negate" then
      Put_Line (Integer'Image (Negate (Number (2))));
   else
      raise Program_Error with "unknown differential fixture";
   end if;
end Native_Driver;
