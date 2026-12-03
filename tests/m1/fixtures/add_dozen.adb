function Add_Dozen (Count : in Integer) return Integer with SPARK_Mode is
begin
   -- Ignore this different spelling in the comment: Count + 1.
   return count + 12;
end;
