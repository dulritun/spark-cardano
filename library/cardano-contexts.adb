--  SPDX-License-Identifier: Apache-2.0
--  Unit: Cardano.Contexts (body)
--  Abstract: Evaluates spending queries against native Ada ledger values.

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
   end Model;

   ---------------
   -- Signed_By --
   ---------------
   function Signed_By (Ctx : Spending_Context; Key : Key_Hash) return Boolean is
   begin
      return Ctx.Info.Required_Signers.Contains (Key);
   end Signed_By;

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

   -----------------------
   -- Pays_Own_Value_To --
   -----------------------
   function Pays_Own_Value_To (Ctx : Spending_Context; Key : Key_Hash)
     return Boolean is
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
                  return False;
               end if;
               Own := Position;
            elsif Input.Resolved.Destination.Credential = Script then
               return False;
            end if;
         end;
      end loop;
      if not Input_Lists.Has_Element (Own) then
         return False;
      end if;
      for Output of Ctx.Info.Outputs loop
         if Output.Destination = (Verification_Key, Key, True)
           and then Output.Value = Ctx.Info.Inputs (Own).Resolved.Value
         then
            return True;
         end if;
      end loop;
      return False;
   end Pays_Own_Value_To;
end Cardano.Contexts;
