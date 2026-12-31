--  SPDX-License-Identifier: Apache-2.0
--  Unit: Cardano.Contexts (spec)
--  Abstract: Exposes ledger-supplied spending and minting contexts to Ada predicates
--    and supplies a typed transaction model for native execution.

with Ada.Containers.Ordered_Maps;
with Ada.Containers.Vectors;
with Ada.Numerics.Big_Numbers.Big_Integers;
with Ada.Strings.Bounded;
with Interfaces;

package Cardano.Contexts with SPARK_Mode is
   type Bytes is array (Positive range <>) of Interfaces.Unsigned_8;
   subtype Key_Hash is Bytes (1 .. 28);
   subtype POSIX_Time is Ada.Numerics.Big_Numbers.Big_Integers.Valid_Big_Integer;
   type Spending_Context is private;
   type Minting_Context is private;
   type Script_Purpose is (Minting, Spending, Rewarding, Certifying, Voting, Proposing);
   type Policy_Context (Kind : Script_Purpose) is private;
   subtype Multi_Context is Policy_Context;
   subtype Rewarding_Context is Policy_Context (Rewarding);
   subtype Certifying_Context is Policy_Context (Certifying);
   subtype Voting_Context is Policy_Context (Voting);
   subtype Proposing_Context is Policy_Context (Proposing);

   --  Test the required signer hashes in the transaction body. The ledger
   --  independently requires a valid witness from each listed signer.
   function Signed_By (Ctx : Spending_Context; Key : Key_Hash) return Boolean
     with Global => null;

   function Signed_By (Ctx : Minting_Context; Key : Key_Hash) return Boolean
     with Global => null;

   function Signed_By (Ctx : Policy_Context; Key : Key_Hash) return Boolean
     with Global => null;
   --  The V3 ScriptInfo discriminant (minting = 0 through proposing = 5).
   function Purpose_Is (Ctx : Multi_Context; Tag : Integer) return Boolean with Global => null;
   --  Select the withdrawal for the current script credential.
   function Withdraws_Exactly (Ctx : Rewarding_Context; Lovelace : Ada.Numerics.Big_Numbers.Big_Integers.Valid_Big_Integer) return Boolean with Global => null;
   --  Compare the V3 TxCert, Voter or GovernanceAction constructor index.
   function Certificate_Is (Ctx : Certifying_Context; Tag : Integer) return Boolean with Global => null;
   function Voter_Is (Ctx : Voting_Context; Tag : Integer) return Boolean with Global => null;
   function Proposal_Is (Ctx : Proposing_Context; Tag : Integer) return Boolean with Global => null;

   --  The mint entry for the executing policy must contain exactly this one
   --  name (up to 32 bytes) and signed nonzero quantity.
   function Mints_Exactly
     (Ctx : Minting_Context; Name : Bytes;
      Quantity : Ada.Numerics.Big_Numbers.Big_Integers.Valid_Big_Integer)
      return Boolean with Global => null;

   --  True when the upper endpoint is finite and excludes the deadline.
   function Before_Deadline (Ctx : Spending_Context; Deadline : POSIX_Time)
     return Boolean with Global => null;

   --  True when the lower endpoint is finite and at or after the deadline.
   function At_Or_After (Ctx : Spending_Context; Deadline : POSIX_Time)
     return Boolean with Global => null;

   --  Require a single ordinary script input matching the spending reference
   --  and one enterprise key output carrying exactly its entire value.
   function Pays_Own_Value_To (Ctx : Spending_Context; Key : Key_Hash)
     return Boolean with Global => null;

   --  Require one ordinary script input and exactly one output to that same
   --  enterprise script address, with identical value and inline integer datum.
   function Continues_With
     (Ctx : Spending_Context; Next_Datum : Ada.Numerics.Big_Numbers.Big_Integers.Valid_Big_Integer)
      return Boolean with Global => null;

   --  Native clients can construct typed ledger values for differential tests.
   --  Each Plutus wrapper obtains its context from the ledger.
   package Model with SPARK_Mode => Off is
      package Integers renames Ada.Numerics.Big_Numbers.Big_Integers;
      package Asset_Names is new Ada.Strings.Bounded.Generic_Bounded_Length (32);
      type Asset_Id is record
         Policy : Key_Hash;
         Name   : Asset_Names.Bounded_String;
      end record;
      function "<" (Left, Right : Asset_Id) return Boolean;
      package Tokens is new Ada.Containers.Ordered_Maps
        (Key_Type => Asset_Id, Element_Type => Integers.Big_Integer, "=" => Integers."=");
      type Asset_Value is record
         Lovelace : Integers.Big_Integer := Integers.To_Big_Integer (0);
         Assets   : Tokens.Map;
      end record;
      type Payment_Credential is (Verification_Key, Script);
      type Stake_Kind is (Absent, Stake_Key, Stake_Script, Stake_Pointer);
      type Stake_Reference (Kind : Stake_Kind := Absent) is record
         case Kind is
            when Stake_Key | Stake_Script => Hash : Key_Hash;
            when Stake_Pointer => Slot, Transaction, Certificate : Integers.Valid_Big_Integer;
            when Absent => null;
         end case;
      end record;
      No_Stake : constant Stake_Reference := (Kind => Absent);
      type Address is record
         Credential : Payment_Credential;
         Hash       : Key_Hash;
         Stake      : Stake_Reference := No_Stake;
      end record;
      type Output_Reference is record
         Transaction_Id : Bytes (1 .. 32);
         Index          : Natural;
      end record;
      type Transaction_Output is record
         Destination : Address;
         Value       : Asset_Value;
      end record;
      type Transaction_Input is record
         Reference : Output_Reference;
         Resolved  : Transaction_Output;
      end record;
      package Input_Lists is new Ada.Containers.Vectors (Positive, Transaction_Input);
      package Output_Lists is new Ada.Containers.Vectors (Positive, Transaction_Output);
      package Key_Lists is new Ada.Containers.Vectors (Positive, Key_Hash);
      type Bound_Kind is (Negative_Infinity, Finite, Positive_Infinity);
      type Time_Bound (Kind : Bound_Kind := Finite) is record
         Closed : Boolean := True;
         case Kind is
            when Finite => Instant : POSIX_Time := Integers.To_Big_Integer (0);
            when others => null;
         end case;
      end record;
      --  Output positions in the Ada vector start at one. An absent entry
      --  represents an output without an inline integer datum.
      package Integer_Datums is new Ada.Containers.Ordered_Maps
        (Key_Type => Positive, Element_Type => Integers.Big_Integer, "=" => Integers."=");
      type Transaction_Info is record
         Inline_Integers  : Integer_Datums.Map;
         Mint             : Tokens.Map;
         Inputs           : Input_Lists.Vector;
         Outputs          : Output_Lists.Vector;
         Required_Signers : Key_Lists.Vector;
         Lower            : Time_Bound := (Negative_Infinity, True);
         Upper            : Time_Bound := (Positive_Infinity, True);
      end record;
      function For_Spending (Info : Transaction_Info; Own_Input : Output_Reference)
        return Spending_Context;
      function For_Minting (Info : Transaction_Info; Own_Policy : Key_Hash)
        return Minting_Context;
      function Consumes (Ctx : Minting_Context; Ref : Output_Reference) return Boolean;
      function Own_Reference (Ctx : Spending_Context) return Output_Reference;
      function Input_At (Ctx : Spending_Context; Ref : Output_Reference) return Transaction_Input;
      function Input_At (Ctx : Minting_Context; Ref : Output_Reference) return Transaction_Input;
      function Output_At (Ctx : Spending_Context; Index : Integer) return Transaction_Output;
      function Output_At (Ctx : Minting_Context; Index : Integer) return Transaction_Output;
      function For_Policy
        (Info : Transaction_Info; Kind : Script_Purpose; Variant : Natural := 0;
         Withdrawal : Integers.Valid_Big_Integer := Integers.To_Big_Integer (0))
         return Policy_Context;
   end Model;

private
   pragma SPARK_Mode (Off);
   type Spending_Context is record
      Info      : Model.Transaction_Info;
      Own_Input : Model.Output_Reference;
   end record;
   type Policy_Context (Kind : Script_Purpose) is record
      Info       : Model.Transaction_Info;
      Variant    : Natural;
      Withdrawal : Model.Integers.Valid_Big_Integer;
   end record;
   type Minting_Context is record
      Info       : Model.Transaction_Info;
      Own_Policy : Key_Hash;
   end record;
end Cardano.Contexts;
