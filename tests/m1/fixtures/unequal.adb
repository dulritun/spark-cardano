function Unequal (Gate : Boolean; Value : Integer) return Boolean with SPARK_Mode is
begin
   return Gate /= (Value - 1 < Value);
end Unequal;
