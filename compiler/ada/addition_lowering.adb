--  SPDX-License-Identifier: Apache-2.0
--  Unit: Addition_Lowering (body)
--  Abstract: Emits a signed 32-bit addition with an overflow guard derived
--    from the addend.

package body Addition_Lowering with SPARK_Mode is
   pragma Compile_Time_Error
     (Integer'First /= -2 ** 31 or else Integer'Last /= 2 ** 31 - 1,
      "addition lowering requires signed 32-bit Integer");

   subtype Source_Range is Long_Long_Integer
     range Long_Long_Integer (Integer'First) .. Long_Long_Integer (Integer'Last);

   ---------------------
   -- Last_Safe_Input --
   ---------------------
   function Last_Safe_Input (Addend : Natural) return Natural is
     (Integer'Last - Addend)
   with Post =>
     Long_Long_Integer (Last_Safe_Input'Result) + Long_Long_Integer (Addend)
       = Source_Range'Last;

   --  The target compares x with this same threshold. Widening the sum lets
   --  the specification also describe inputs that overflow the source type.
   procedure Prove_Addition_Guard (Value : Integer; Addend : Natural)
     with Ghost,
          Post =>
            (Value <= Last_Safe_Input (Addend)) =
            (Long_Long_Integer (Value) + Long_Long_Integer (Addend)
               in Source_Range);

   --------------------------
   -- Prove_Addition_Guard --
   --------------------------
   procedure Prove_Addition_Guard (Value : Integer; Addend : Natural) is null;

   ------------
   -- Render --
   ------------
   function Render (Addend : Natural) return String is
      Limit : constant Natural := Last_Safe_Input (Addend);
   begin
      --  Natural'Image supplies the space between 'integer' and its literal.
      return "(program 1.0.0 (lam x " &
        "(force [(force (builtin ifThenElse)) " &
        "[(builtin lessThanEqualsInteger) x (con integer" & Natural'Image (Limit) & ")] " &
        "(delay [(builtin addInteger) x (con integer" & Natural'Image (Addend) & ")]) " &
        "(delay (force [(force (builtin trace)) " &
        "(con string ""spark-cardano:integer-overflow"") (delay (error))]))])))";
   end Render;
end Addition_Lowering;
