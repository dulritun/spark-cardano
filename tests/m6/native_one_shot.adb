--  SPDX-License-Identifier: Apache-2.0
--  Unit: Native_One_Shot (body)
--  Abstract: Exercises the native policy with distinct input references and
--    an exact mint under the executing policy.

with Cardano.Contexts;
with Cardano.Transactions;
with One_Shot;

---------------------
-- Native_One_Shot --
---------------------
procedure Native_One_Shot is
   use Cardano.Contexts;
   use Model;
   Seed  : constant Cardano.Transactions.Output_Reference :=
     (Transaction_Id => (others => 1), Index => 0);
   Own   : constant Key_Hash := (others => 2);
   Token : constant Bytes := (16#53#, 16#50#, 16#43#);
   Info  : Transaction_Info;
   Input : Transaction_Input;
begin
   Info.Mint.Insert ((Own, Asset_Names.To_Bounded_String ("SPC")), Integers.To_Big_Integer (1));
   pragma Assert (not One_Shot (Seed, Token, 0, For_Minting (Info, Own)));
   Input.Reference := (Transaction_Id => Seed.Transaction_Id, Index => 1);
   Info.Inputs.Append (Input);
   pragma Assert (not One_Shot (Seed, Token, 0, For_Minting (Info, Own)));
   Input.Reference := (Transaction_Id => (others => 3), Index => 0);
   Info.Inputs.Append (Input);
   pragma Assert (not One_Shot (Seed, Token, 0, For_Minting (Info, Own)));
   Input.Reference := (Transaction_Id => Seed.Transaction_Id, Index => Seed.Index);
   Info.Inputs.Append (Input);
   pragma Assert (One_Shot (Seed, Token, 0, For_Minting (Info, Own)));
   pragma Assert (not One_Shot (Seed, Token, 1, For_Minting (Info, Own)));
   Info.Mint.Replace ((Own, Asset_Names.To_Bounded_String ("SPC")), Integers.To_Big_Integer (2));
   pragma Assert (not One_Shot (Seed, Token, 0, For_Minting (Info, Own)));
end Native_One_Shot;
