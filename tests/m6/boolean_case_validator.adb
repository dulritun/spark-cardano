--  SPDX-License-Identifier: Apache-2.0
--  Unit: Boolean_Case_Validator (body)
--  Abstract: Exercise ordinary conditional, negation and short-circuit paths.

with Cardano.Contexts;

----------------------------
-- Boolean_Case_Validator --
----------------------------
function Boolean_Case_Validator
  (Datum, Redeemer : Integer; Ctx : Cardano.Contexts.Spending_Context)
   return Boolean with SPARK_Mode
is
begin
   if Redeemer = 0 then
      return Datum = 0;
   else
      return ((Datum < 0 and then Datum + 1 < 0)
              or else (Redeemer = 1 or else Datum + 1 > 0))
        and then not (Redeemer = 3);
   end if;
end Boolean_Case_Validator;
