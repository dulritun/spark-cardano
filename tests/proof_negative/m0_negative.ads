package M0_Negative with SPARK_Mode is
   function Negate (Value : Boolean) return Boolean
     with Post => Negate'Result = not Value;
end M0_Negative;
