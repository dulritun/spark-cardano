--  SPDX-License-Identifier: Apache-2.0
--  Unit: Issued_Token (body)
--  Abstract: Requires the deployment's issuer to authorize exactly one unit
--    of its named token to be issued or burned in each transaction.

with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;
with Cardano.Contexts;

------------------
-- Issued_Token --
------------------
function Issued_Token
  (Issuer : Cardano.Contexts.Key_Hash; Token : Cardano.Contexts.Bytes;
   Action : Integer; Ctx : Cardano.Contexts.Minting_Context) return Boolean
  with SPARK_Mode
is
begin
   return Cardano.Contexts.Signed_By (Ctx, Issuer)
     and then ((Action = 0 and then Cardano.Contexts.Mints_Exactly (Ctx, Token, 1))
               or else (Action = 1 and then Cardano.Contexts.Mints_Exactly (Ctx, Token, -1)));
end Issued_Token;
