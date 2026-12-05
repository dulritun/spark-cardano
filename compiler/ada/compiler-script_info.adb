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

   ---------------------
   -- Checked_Variant --
   ---------------------
   function Checked_Variant (Value : String; Sizes : Arities; Body_Term : String) return String is
      Choice : Unbounded_String := +"(error)";
   begin
      for N in reverse Sizes'Range loop
         declare
            Fields : Field_Names (1 .. Sizes (N));
         begin
            Choice := +Select_Branch
              ("variantTag", N, Constructor (Value, Index (N), Fields, "variantTag"), To_String (Choice));
         end;
      end loop;
      return Bind ("variantTag", Tag (Value), Bind ("checkedVariant", To_String (Choice), Body_Term));
   end Checked_Variant;

   ----------------------
   -- Check_Credential --
   ----------------------
   function Check_Credential (Value : String; Script_Only : Boolean; Body_Term : String) return String is
      Hash : constant String := Bind ("credentialHash", Checked_Bytes ("[(builtin unBData) hash]", 28), Body_Term);
      Script : constant String := Constructor (Value, "1", (1 => +"hash"), Hash);
   begin
      if Script_Only then
         return Script;
      end if;
      return Select_Branch (Tag (Value), 0, Constructor (Value, "0", (1 => +"hash"), Hash), Script);
   end Check_Credential;

   -------------------
   -- Check_Purpose --
   -------------------
   function Check_Purpose (Number : Natural; Body_Term : String) return String is
      Nonnegative_Index : constant String := "[(builtin lessThanEqualsInteger) (con integer 0) [(builtin unIData) indexData]]";
   begin
      case Number is
         when 0 =>
            return Constructor ("purposeInfo", "0", (1 => +"hash"),
              Bind ("policyHash", Checked_Bytes ("[(builtin unBData) hash]", 28), Body_Term));
         when 1 =>
            return Constructor ("purposeInfo", "1", (+"reference", +"datumOption"),
              Constructor ("reference", "0", (+"txid", +"indexData"),
                Bind ("checkedId", Checked_Bytes ("[(builtin unBData) txid]", 32),
                  Require (Nonnegative_Index, Checked_Variant ("datumOption", (1, 0), Body_Term)))));
         when 2 =>
            return Constructor ("purposeInfo", "2", (1 => +"ownCredential"),
              Check_Credential ("ownCredential", True, Body_Term));
         when 3 =>
            return Constructor ("purposeInfo", "3", (+"indexData", +"certificate"),
              Require (Nonnegative_Index, Checked_Variant
                ("certificate", (2, 2, 2, 3, 2, 1, 2, 2, 2, 2, 1), Body_Term)));
         when 4 =>
            --  Stake pools have key credentials. Only committee and DRep
            --  script credentials can produce a Plutus voting invocation.
            return Constructor ("purposeInfo", "4", (1 => +"voter"),
              Bind ("variantTag", Tag ("voter"),
                Bind ("credential", Select_Branch ("variantTag", 0,
                  Constructor ("voter", "0", (1 => +"cred"), "cred"),
                  Constructor ("voter", "1", (1 => +"cred"), "cred")),
                  Check_Credential ("credential", True, Body_Term))));
         when 5 =>
            return Constructor ("purposeInfo", "5", (+"indexData", +"proposal"),
              Require (Nonnegative_Index,
                Constructor ("proposal", "0", (+"deposit", +"refundCredential", +"action"),
                  Require ("[(builtin lessThanEqualsInteger) (con integer 0) [(builtin unIData) deposit]]",
                    Check_Credential ("refundCredential", False,
                      Checked_Variant ("action", (3, 2, 2, 1, 4, 2, 0), Body_Term))))));
         when others =>
            raise Program_Error;
      end case;
   end Check_Purpose;

   ------------------
   -- With_Purpose --
   ------------------
   function With_Purpose (Kind : Policy_Context_Kind; Body_Term : String) return String is
      Choice : Unbounded_String := +"(error)";
   begin
      if Kind = Multi then
         for N in reverse 0 .. 5 loop
            Choice := +Select_Branch ("tag", N, Check_Purpose (N, "(con integer " & Index (N) & ")"), To_String (Choice));
         end loop;
         return Bind ("tag", Tag ("purposeInfo"), Bind ("purposeTag", To_String (Choice), Body_Term));
      end if;
      return Check_Purpose (Context_Kind'Pos (Kind) - Context_Kind'Pos (Rewarding) + 2, Body_Term);
   end With_Purpose;
end Compiler.Script_Info;
