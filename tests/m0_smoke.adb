--  SPDX-License-Identifier: Apache-2.0
--  Unit: M0_Smoke (body)
--  Abstract: Checks native increment results and intermediate overflow.

with Ada.Text_IO;
with M0_Increment;

procedure M0_Smoke is
   function Intermediate_Overflow (Value, Addend : Integer) return Integer is
   begin
      return (Value + 1) + Addend;
   end Intermediate_Overflow;
begin
   if M0_Increment.Increment (6) /= 7
     or else M0_Increment.Increment (Integer'Last - 1) /= Integer'Last
   then
      raise Program_Error with "increment smoke test failed";
   end if;

   begin
      Ada.Text_IO.Put_Line
        ("Unexpected result:" & Intermediate_Overflow (Integer'Last, -1)'Image);
      raise Program_Error with "expected intermediate overflow";
   exception
      when Constraint_Error =>
         Ada.Text_IO.Put_Line ("Intermediate overflow raised Constraint_Error");
   end;

   Ada.Text_IO.Put_Line
     ("Integer bounds:" & Integer'First'Image & " .." & Integer'Last'Image);
   Ada.Text_IO.Put_Line
     ("Integer base bounds:" & Integer'Base'First'Image & " .."
      & Integer'Base'Last'Image);
   Ada.Text_IO.Put_Line ("M0 smoke passed");
end M0_Smoke;
