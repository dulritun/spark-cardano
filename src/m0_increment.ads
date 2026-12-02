package M0_Increment with SPARK_Mode is
   function Increment (Value : Integer) return Integer
     with Pre  => Value < Integer'Last,
          Post => Increment'Result = Value + 1;
end M0_Increment;
