package Addition_Lowering with SPARK_Mode, Pure is
   --  Emit a closed UPLC 1.0.0 function on signed 32-bit Integer arguments.
   ------------
   -- Render --
   ------------
   function Render (Addend : Natural) return String;
end Addition_Lowering;
