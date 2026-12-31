--  SPDX-License-Identifier: Apache-2.0
--  Unit: Cardano.Contexts (body)
--  Abstract: Evaluates spending and minting queries against native Ada ledger values.

package body Cardano.Contexts with SPARK_Mode => Off is
   use Model;
   use type Integers.Big_Integer;
   use type Asset_Names.Bounded_String;

   package body Model is
      ---------
      -- "<" --
      ---------
      function "<" (Left, Right : Asset_Id) return Boolean is
      begin
         return Left.Policy < Right.Policy
           or else (Left.Policy = Right.Policy and then Left.Name < Right.Name);
      end "<";

      ------------------
      -- For_Spending --
      ------------------
      function For_Spending (Info : Transaction_Info; Own_Input : Output_Reference)
        return Spending_Context is
      begin
         return (Info, Own_Input);
      end For_Spending;

      -----------------
      -- For_Minting --
      -----------------
      function For_Minting (Info : Transaction_Info; Own_Policy : Key_Hash)
        return Minting_Context is
      begin
         return (Info, Own_Policy);
      end For_Minting;

      --------------
      -- Consumes --
      --------------
      function Consumes (Ctx : Minting_Context; Ref : Output_Reference) return Boolean is
        (for some Input of Ctx.Info.Inputs => Input.Reference = Ref);

      -------------------
      -- Own_Reference --
      -------------------
      function Own_Reference (Ctx : Spending_Context) return Output_Reference is (Ctx.Own_Input);

      ----------------
      -- Find_Input --
      ----------------
      function Find_Input (Inputs : Input_Lists.Vector; Ref : Output_Reference) return Transaction_Input is
         Found : Natural := 0;
      begin
         for I in Inputs.First_Index .. Inputs.Last_Index loop
            if Inputs (I).Reference.Index > 65_535 then
               raise Constraint_Error with "input reference index exceeds the Conway range";
            elsif Inputs (I).Reference = Ref then
               if Found /= 0 then
                  raise Constraint_Error with "duplicate ordinary input reference";
               end if;
               Found := I;
            end if;
         end loop;
         if Found = 0 then
            raise Constraint_Error with "ordinary input reference was not found";
         end if;
         return Inputs (Found);
      end Find_Input;

      --------------
      -- Input_At --
      --------------
      function Input_At (Ctx : Spending_Context; Ref : Output_Reference) return Transaction_Input is
        (Find_Input (Ctx.Info.Inputs, Ref));

      --------------
      -- Input_At --
      --------------
      function Input_At (Ctx : Minting_Context; Ref : Output_Reference) return Transaction_Input is
        (Find_Input (Ctx.Info.Inputs, Ref));

      ---------------------
      -- Selected_Output --
      ---------------------
      function Selected_Output (Outputs : Output_Lists.Vector; Index : Integer) return Transaction_Output is
      begin
         --  Conway positions start at zero. The Ada vector starts at one.
         if Index < 0 or else Index >= Outputs.Last_Index then
            raise Constraint_Error with "transaction output index is out of range";
         end if;
         return Outputs (Index + 1);
      end Selected_Output;

      ---------------
      -- Output_At --
      ---------------
      function Output_At (Ctx : Spending_Context; Index : Integer) return Transaction_Output is
        (Selected_Output (Ctx.Info.Outputs, Index));

      ---------------
      -- Output_At --
      ---------------
      function Output_At (Ctx : Minting_Context; Index : Integer) return Transaction_Output is
        (Selected_Output (Ctx.Info.Outputs, Index));

      ----------------
      -- For_Policy --
      ----------------
      function For_Policy
        (Info : Transaction_Info; Kind : Script_Purpose; Variant : Natural := 0;
         Withdrawal : Integers.Valid_Big_Integer := Integers.To_Big_Integer (0))
         return Policy_Context is
        ((Kind, Info, Variant, Withdrawal));
   end Model;

   ---------------
   -- Signed_By --
   ---------------
   function Signed_By (Ctx : Spending_Context; Key : Key_Hash) return Boolean is
   begin
      return Ctx.Info.Required_Signers.Contains (Key);
   end Signed_By;

   ---------------
   -- Signed_By --
   ---------------
   function Signed_By (Ctx : Minting_Context; Key : Key_Hash) return Boolean is
   begin
      return Ctx.Info.Required_Signers.Contains (Key);
   end Signed_By;

   ---------------
   -- Signed_By --
   ---------------
   function Signed_By (Ctx : Policy_Context; Key : Key_Hash) return Boolean is
     (Ctx.Info.Required_Signers.Contains (Key));

   ----------------
   -- Purpose_Is --
   ----------------
   function Purpose_Is (Ctx : Multi_Context; Tag : Integer) return Boolean is
     (Script_Purpose'Pos (Ctx.Kind) = Tag);

   -----------------------
   -- Withdraws_Exactly --
   -----------------------
   function Withdraws_Exactly (Ctx : Rewarding_Context; Lovelace : Ada.Numerics.Big_Numbers.Big_Integers.Valid_Big_Integer) return Boolean is
     (Ctx.Withdrawal = Lovelace and then Lovelace >= 0);

   --------------------
   -- Certificate_Is --
   --------------------
   function Certificate_Is (Ctx : Certifying_Context; Tag : Integer) return Boolean is
     (Ctx.Variant = Tag);

   --------------
   -- Voter_Is --
   --------------
   function Voter_Is (Ctx : Voting_Context; Tag : Integer) return Boolean is
     (Ctx.Variant = Tag);

   -----------------
   -- Proposal_Is --
   -----------------
   function Proposal_Is (Ctx : Proposing_Context; Tag : Integer) return Boolean is
     (Ctx.Variant = Tag);

   -------------------
   -- Mints_Exactly --
   -------------------
   function Mints_Exactly
     (Ctx : Minting_Context; Name : Bytes; Quantity : Integers.Valid_Big_Integer)
      return Boolean
   is
      Found : Boolean := False;
   begin
      if Name'Length > 32 or else Quantity = 0 then
         return False;
      end if;
      for Position in Ctx.Info.Mint.Iterate loop
         declare
            Asset : constant Asset_Id := Tokens.Key (Position);
         begin
            if Asset.Policy = Ctx.Own_Policy then
               if Found or else Asset_Names.Length (Asset.Name) /= Name'Length
                 or else Tokens.Element (Position) /= Quantity
               then
                  return False;
               end if;
               for I in Name'Range loop
                  if Asset_Names.Element (Asset.Name, I - Name'First + 1) /=
                    Character'Val (Name (I))
                  then
                     return False;
                  end if;
               end loop;
               Found := True;
            end if;
         end;
      end loop;
      return Found;
   end Mints_Exactly;

   ---------------------
   -- Before_Deadline --
   ---------------------
   function Before_Deadline (Ctx : Spending_Context; Deadline : POSIX_Time)
     return Boolean is
      Upper : Time_Bound renames Ctx.Info.Upper;
   begin
      return Upper.Kind = Finite and then
        (Upper.Instant < Deadline or else
         (Upper.Instant = Deadline and then not Upper.Closed));
   end Before_Deadline;

   -----------------
   -- At_Or_After --
   -----------------
   function At_Or_After (Ctx : Spending_Context; Deadline : POSIX_Time)
     return Boolean is
      Lower : Time_Bound renames Ctx.Info.Lower;
   begin
      return Lower.Kind = Finite and then Lower.Instant >= Deadline;
   end At_Or_After;

   ----------------------
   -- Own_Script_Input --
   ----------------------
   function Own_Script_Input (Ctx : Spending_Context) return Input_Lists.Cursor is
      Own : Input_Lists.Cursor := Input_Lists.No_Element;
   begin
      for Position in Ctx.Info.Inputs.Iterate loop
         declare
            Input : Transaction_Input renames Ctx.Info.Inputs (Position);
         begin
            if Input.Reference = Ctx.Own_Input then
               if Input.Resolved.Destination.Credential /= Script or else
                 Input_Lists.Has_Element (Own)
               then
                  return Input_Lists.No_Element;
               end if;
               Own := Position;
            elsif Input.Resolved.Destination.Credential = Script then
               return Input_Lists.No_Element;
            end if;
         end;
      end loop;
      return Own;
   end Own_Script_Input;

   -----------------------
   -- Pays_Own_Value_To --
   -----------------------
   function Pays_Own_Value_To (Ctx : Spending_Context; Key : Key_Hash)
     return Boolean is
      Own : constant Input_Lists.Cursor := Own_Script_Input (Ctx);
   begin
      if not Input_Lists.Has_Element (Own) then
         return False;
      end if;
      for Output of Ctx.Info.Outputs loop
         if Output.Destination = (Verification_Key, Key, No_Stake)
           and then Output.Value = Ctx.Info.Inputs (Own).Resolved.Value
         then
            return True;
         end if;
      end loop;
      return False;
   end Pays_Own_Value_To;

   --------------------
   -- Continues_With --
   --------------------
   function Continues_With (Ctx : Spending_Context; Next_Datum : Integers.Valid_Big_Integer)
     return Boolean
   is
      Own : constant Input_Lists.Cursor := Own_Script_Input (Ctx);
      Found : Boolean := False;
   begin
      if not Input_Lists.Has_Element (Own) then
         return False;
      end if;
      declare
         Locked : Transaction_Output renames Ctx.Info.Inputs (Own).Resolved;
      begin
         if Locked.Destination.Stake.Kind /= Absent then
            return False;
         end if;
         for I in Ctx.Info.Outputs.First_Index .. Ctx.Info.Outputs.Last_Index loop
            if Ctx.Info.Outputs (I).Destination = Locked.Destination then
               if Found or else Ctx.Info.Outputs (I).Value /= Locked.Value
                 or else not Ctx.Info.Inline_Integers.Contains (I)
                 or else Ctx.Info.Inline_Integers (I) /= Next_Datum
               then
                  return False;
               end if;
               Found := True;
            end if;
         end loop;
         return Found;
      end;
   end Continues_With;
end Cardano.Contexts;
