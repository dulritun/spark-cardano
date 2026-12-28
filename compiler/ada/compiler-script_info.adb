--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Script_Info (body)
--  Abstract: Checks ledger-supplied purpose tags, constructor arities, indices
--    and credential widths before invoking a configured policy.

with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Compiler.Data_Decoding; use Compiler.Data_Decoding;

package body Compiler.Script_Info is
   use Compiler.IR;
   function "+" (Value : String) return Unbounded_String renames To_Unbounded_String;

   -----------
   -- Index --
   -----------
   function Index (N : Natural) return String is
     (Ada.Strings.Fixed.Trim (N'Image, Ada.Strings.Both));

   ---------
   -- Tag --
   ---------
   function Tag (Value : String) return String is
     ("[(force (force (builtin fstPair))) [(builtin unConstrData) " & Value & "]]");

   -------------------
   -- Select_Branch --
   -------------------
   function Select_Branch (Discriminant : String; N : Natural; Yes, No : String) return String is
     ("(force [(force (builtin ifThenElse)) [(builtin equalsInteger) " & Discriminant &
      " (con integer " & Index (N) & ")] (delay " & Yes & ") (delay " & No & ")])");

   type Arities is array (Natural range <>) of Natural;

   ------------------
   -- With_Purpose --
   ------------------
   function With_Purpose (Kind : Policy_Context_Kind; Body_Term : String; Direct : Boolean := False; Spending_Only : Boolean := False) return String is
      -----------------
      -- Decode_Node --
      -----------------
      function Decode_Node (Value, Tag : String; Fields : Field_Names; Continuation : String) return String is
        (Data_Decoding.Constructor (Value, Tag, Fields, Continuation, Direct));

      --  Preserve the explicit script error for unknown and negative
      --  tags instead of producing a machine-level case-index failure.
      ------------------
      -- Guarded_Case --
      ------------------
      function Guarded_Case (Name : String; Last : Natural; Choice : String) return String is
        ("(case [(builtin lessThanInteger) " & Name & " (con integer 0)] " &
         "(case [(builtin lessThanEqualsInteger) " & Name & " (con integer " & Index (Last) &
         ")] (error) " & Choice & ") (error))");

      ---------------------
      -- Checked_Variant --
      ---------------------
      function Checked_Variant (Value : String; Sizes : Arities; Body_Term : String) return String is
         Choice : Unbounded_String := +"(error)";
      begin
         if Direct then
            Choice := +"(case variantTag";
            for N in Sizes'Range loop
               declare
                  Fields : Field_Names (1 .. Sizes (N));
               begin
                  Append (Choice, " " & Bind_Fields (Fields, "variantTag", True));
               end;
            end loop;
            return Bind ("variantTag",
              "(case [(builtin unConstrData) " & Value & "] (lam variantTag (lam xs " &
              Guarded_Case ("variantTag", Sizes'Last, To_String (Choice) & ")") & ")))", Body_Term);
         end if;
         for N in reverse Sizes'Range loop
            declare
               Fields : Field_Names (1 .. Sizes (N));
            begin
               Choice := +Select_Branch
                 ("variantTag", N, Decode_Node (Value, Index (N), Fields, "variantTag"), To_String (Choice));
            end;
         end loop;
         return Bind ("variantTag", Tag (Value), Bind ("checkedVariant", To_String (Choice), Body_Term));
      end Checked_Variant;

      ----------------------
      -- Check_Credential --
      ----------------------
      function Check_Credential (Value : String; Script_Only : Boolean; Body_Term : String) return String is
         Hash : constant String := Bind ("credentialHash", Checked_Bytes ("[(builtin unBData) hash]", 28), Body_Term);
         Script : constant String := Decode_Node (Value, "1", (1 => +"hash"), Hash);
      begin
         if Script_Only then
            return Script;
         end if;
         return Select_Branch (Tag (Value), 0, Decode_Node (Value, "0", (1 => +"hash"), Hash), Script);
      end Check_Credential;

      -------------------
      -- Check_Purpose --
      -------------------
      function Check_Purpose (Number : Natural; Body_Term : String) return String is
         Nonnegative_Index : constant String := "[(builtin lessThanEqualsInteger) (con integer 0) [(builtin unIData) indexData]]";
      begin
         case Number is
            when 0 =>
               return Decode_Node ("purposeInfo", "0", (1 => +"hash"),
                 Bind ("policyHash", Checked_Bytes ("[(builtin unBData) hash]", 28), Body_Term));
            when 1 =>
               return Decode_Node ("purposeInfo", "1", (+"reference", +"datumOption"),
                 Decode_Node ("reference", "0", (+"txid", +"indexData"),
                   Bind ("checkedId", Checked_Bytes ("[(builtin unBData) txid]", 32),
                     Require (Nonnegative_Index, Checked_Variant ("datumOption", (1, 0), Body_Term)))));
            when 2 =>
               return Decode_Node ("purposeInfo", "2", (1 => +"ownCredential"),
                 Check_Credential ("ownCredential", True, Body_Term));
            when 3 =>
               return Decode_Node ("purposeInfo", "3", (+"indexData", +"certificate"),
                 Require (Nonnegative_Index, Checked_Variant
                   ("certificate", (2, 2, 2, 3, 2, 1, 2, 2, 2, 2, 1), Body_Term)));
            when 4 =>
               --  Stake pools have key credentials. Only committee and DRep
               --  script credentials can produce a Plutus voting invocation.
               return Decode_Node ("purposeInfo", "4", (1 => +"voter"),
                 Bind ("variantTag", Tag ("voter"),
                   Bind ("credential", Select_Branch ("variantTag", 0,
                     Decode_Node ("voter", "0", (1 => +"cred"), "cred"),
                     Decode_Node ("voter", "1", (1 => +"cred"), "cred")),
                     Check_Credential ("credential", True, Body_Term))));
            when 5 =>
               return Decode_Node ("purposeInfo", "5", (+"indexData", +"proposal"),
                 Require (Nonnegative_Index,
                   Decode_Node ("proposal", "0", (+"deposit", +"refundCredential", +"action"),
                     Require ("[(builtin lessThanEqualsInteger) (con integer 0) [(builtin unIData) deposit]]",
                       Check_Credential ("refundCredential", False,
                         Checked_Variant ("action", (3, 2, 2, 1, 4, 2, 0), Body_Term))))));
            when others =>
               raise Program_Error;
         end case;
      end Check_Purpose;

      Choice : Unbounded_String := +"(error)";
   begin
      if Spending_Only then
         --  The spending target must reject every other purpose even for
         --  a constant policy. Retain the full reference and datum checks.
         return Check_Purpose (1, Bind ("purposeTag", "(con integer 1)", Body_Term));
      end if;
      if Kind = Multi then
         if Direct then
            Choice := +"(case tag";
            for N in 0 .. 5 loop
               Append (Choice, " " & Check_Purpose (N, "(con integer " & Index (N) & ")"));
            end loop;
            return Bind ("tag", Tag ("purposeInfo"), Bind ("purposeTag", Guarded_Case ("tag", 5, To_String (Choice) & ")"), Body_Term));
         end if;
         for N in reverse 0 .. 5 loop
            Choice := +Select_Branch ("tag", N, Check_Purpose (N, "(con integer " & Index (N) & ")"), To_String (Choice));
         end loop;
         return Bind ("tag", Tag ("purposeInfo"), Bind ("purposeTag", To_String (Choice), Body_Term));
      end if;
      return Check_Purpose (Context_Kind'Pos (Kind) - Context_Kind'Pos (Rewarding) + 2, Body_Term);
   end With_Purpose;
end Compiler.Script_Info;
