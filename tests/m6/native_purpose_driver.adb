--  SPDX-License-Identifier: Apache-2.0
--  Unit: Native_Purpose_Driver (body)
--  Abstract: Compare the native decisions of typed Conway purpose policies.

with Cardano.Contexts; use Cardano.Contexts;
with Approve_Certificate;
with Approve_Multiple;
with Approve_Proposal;
with Approve_Vote;
with Approve_Withdrawal;

---------------------------
-- Native_Purpose_Driver --
---------------------------
procedure Native_Purpose_Driver is
   use Model;
   Info : Transaction_Info;
   Issuer : constant Key_Hash := (others => 16#11#);
begin
   for Signed in Boolean loop
      if Signed then
         Info.Required_Signers.Append (Issuer);
      end if;
      for Kind in Script_Purpose loop
         declare
            Ctx : constant Policy_Context := For_Policy (Info, Kind);
         begin
            for N in 0 .. 5 loop
               pragma Assert (Approve_Multiple (Issuer, N, Ctx) = (Signed and N = Script_Purpose'Pos (Kind)));
            end loop;
         end;
      end loop;
      pragma Assert (Approve_Withdrawal (Issuer, 0, For_Policy (Info, Rewarding)) = Signed);
      pragma Assert (not Approve_Withdrawal (Issuer, 0, For_Policy (Info, Rewarding, Withdrawal => 1)));
      pragma Assert (Approve_Certificate (Issuer, 0, For_Policy (Info, Certifying, 1)) = Signed);
      pragma Assert (not Approve_Certificate (Issuer, 0, For_Policy (Info, Certifying, 0)));
      pragma Assert (Approve_Vote (Issuer, 0, For_Policy (Info, Voting, 1)) = Signed);
      pragma Assert (not Approve_Vote (Issuer, 0, For_Policy (Info, Voting, 0)));
      pragma Assert (Approve_Proposal (Issuer, 0, For_Policy (Info, Proposing, 0)) = Signed);
      pragma Assert (not Approve_Proposal (Issuer, 0, For_Policy (Info, Proposing, 2)));
   end loop;
end Native_Purpose_Driver;
