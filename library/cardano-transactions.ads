--  SPDX-License-Identifier: Apache-2.0
--  Unit: Cardano.Transactions (spec)
--  Abstract: Exposes typed Conway input and output views and immutable Plutus Data
--    views of all V3 TxInfo fields, the redeemer and the executing ScriptInfo.

with Ada.Numerics.Big_Numbers.Big_Integers;
with Cardano.Contexts;
with Cardano.Data;

package Cardano.Transactions with SPARK_Mode is
   --  A Conway input identifies an output by its transaction hash and
   --  zero-based, unsigned 16-bit index within that transaction.
   type Output_Reference is record
      Transaction_Id : Contexts.Bytes (1 .. 32);
      Index          : Natural range 0 .. 65_535;
   end record;

   --  Payment credential and staking reference presence for an input or output.
   type Payment_Address (Has_Stake_Credential, Stake_Is_Pointer : Boolean := False) is record
      Is_Script    : Boolean;
      Payment_Hash : Contexts.Key_Hash;
      --  True for a staking key, staking script or pointer. False for enterprise addresses.
      Has_Stake_Reference : Boolean;
      --  Guard these projections with Has_Stake_Credential. Enterprise and
      --  pointer addresses have no inline credential.
      case Has_Stake_Credential is
         when True =>
            Stake_Is_Script : Boolean;
            Stake_Hash      : Contexts.Key_Hash;
         when False =>
            --  Read coordinates only after checking Stake_Is_Pointer.
            case Stake_Is_Pointer is
               when True =>
                  Stake_Slot, Stake_Transaction_Index, Stake_Certificate_Index :
                    Ada.Numerics.Big_Numbers.Big_Integers.Valid_Big_Integer;
               when False => null;
            end case;
      end case;
   end record;

   --  Native assets carried by an output. Query by policy and name with Asset_Quantity.
   type Output_Assets is private;
   type Transaction_Output is record
      Address  : Payment_Address;
      Lovelace : Ada.Numerics.Big_Numbers.Big_Integers.Valid_Big_Integer;
      Assets   : Output_Assets;
   end record;

   type Transaction_Input is record
      Reference : Output_Reference;
      Resolved  : Transaction_Output;
   end record;

   --  Output being consumed by this spending script invocation.
   function Own_Reference (Ctx : Contexts.Spending_Context) return Output_Reference with Global => null;

   --  Resolve a unique ordinary input. A missing or duplicate reference fails
   --  validation on-chain and raises Constraint_Error in native execution.
   function Input_At (Ctx : Contexts.Spending_Context; Ref : Output_Reference)
     return Transaction_Input with Global => null;
   function Input_At (Ctx : Contexts.Minting_Context; Ref : Output_Reference)
     return Transaction_Input with Global => null;

   --  Select a newly created transaction output by its zero-based position.
   --  A negative or missing index fails validation and raises Constraint_Error
   --  in native Ada. The returned view exposes its payment credential and lovelace.
   function Output_At (Ctx : Contexts.Spending_Context; Index : Integer)
     return Transaction_Output with Global => null;
   function Output_At (Ctx : Contexts.Minting_Context; Index : Integer)
     return Transaction_Output with Global => null;

   --  Quantity of a native asset on this output, or zero when absent. Policy
   --  contains 28 bytes and Name contains 0 to 32 bytes. A longer name,
   --  ambiguous match or malformed selected quantity fails validation.
   function Asset_Quantity (Output : Transaction_Output; Policy : Contexts.Key_Hash; Name : Contexts.Bytes)
     return Ada.Numerics.Big_Numbers.Big_Integers.Valid_Big_Integer with Global => null;

   --  True when the transaction spends this exact output as an ordinary input.
   function Consumes (Ctx : Contexts.Minting_Context; Ref : Output_Reference)
     return Boolean with Global => null;

   type Transaction_Context is private;
   function Inputs (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Reference_Inputs (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Outputs (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Fee (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Mint (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Certificates (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Withdrawals (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Valid_Range (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Required_Signers (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Redeemers (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Datums (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Transaction_Id (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Votes (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Proposals (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Treasury_Amount (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Treasury_Donation (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Redeemer (Ctx : Transaction_Context) return Data.Value with Global => null;
   function Script_Info (Ctx : Transaction_Context) return Data.Value with Global => null;

   --  Native execution accepts the three-field V3 context in ledger order.
   function From_Data (Context : Data.Value) return Transaction_Context;
private
   pragma SPARK_Mode (Off);
   type Output_Assets is record
      Tokens : Contexts.Model.Tokens.Map;
   end record;
   type Transaction_Context is record
      Tx_Info, Action, Purpose : Data.Value;
   end record;
end Cardano.Transactions;
