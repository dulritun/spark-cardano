package body M0_Negative with SPARK_Mode is
   function Negate (Value : Boolean) return Boolean is
   begin
      -- Deliberately violate the postcondition to exercise the proof gate.
      return Value;
   end Negate;
end M0_Negative;
