function Increment (Value : Integer) return Integer
  with SPARK_Mode,
       Pre  => Value < Integer'Last,
       Post => Increment'Result = Value + 1;
