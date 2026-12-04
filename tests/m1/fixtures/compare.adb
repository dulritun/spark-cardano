--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compare (body)
--  Abstract: Selects one of six integer comparisons through nested branches.

function Compare (Choice : Integer; Left : Integer; Right : Integer)
  return Boolean with SPARK_Mode is
begin
   if Choice < 3 then
      if Choice = 0 then
         return Left < Right;
      else
         if Choice = 1 then
            return Left <= Right;
         else
            return Left = Right;
         end if;
      end if;
   else
      if Choice = 3 then
         return Left > Right;
      else
         if Choice = 4 then
            return Left >= Right;
         else
            return Left /= Right;
         end if;
      end if;
   end if;
end Compare;
