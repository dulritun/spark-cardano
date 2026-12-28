--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Raw_Data (body)
--  Abstract: Implements Data operations using Plutus builtins and structural
--    recursion on strict list tails. Missing required fields fail execution.

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Compiler.Data_Decoding; use Compiler.Data_Decoding;

package body Compiler.Raw_Data is
   use Compiler.IR;
   Bad : constant String := "(error)";
   Zero : constant String := "(con integer 0)";
   One : constant String := "(con integer 1)";
   True_Term : constant String := "(con bool True)";
   False_Term : constant String := "(con bool False)";
   Null_List : constant String := "[(force (builtin nullList)) xs]";
   Head : constant String := "[(force (builtin headList)) xs]";
   Tail : constant String := "[(force (builtin tailList)) xs]";
   First : constant String := "(force (force (builtin fstPair)))";
   Second : constant String := "(force (force (builtin sndPair)))";

   ------------
   -- Branch --
   ------------
   function Branch (Condition, Yes, No : String) return String is
     ("(force [(force (builtin ifThenElse)) " & Condition & " (delay " & Yes & ") (delay " & No & ")])");

   ------------
   -- Choose --
   ------------
   function Choose (Item, Constructor, Map, List, Int, Bytes : String) return String is
     ("(force [(force (builtin chooseData)) " & Item & " (delay " & Constructor & ") (delay " & Map &
      ") (delay " & List & ") (delay " & Int & ") (delay " & Bytes & ")])");

   -----------
   -- Items --
   -----------
   function Items (Allow_Map : Boolean) return String is
     (Choose ("x", "[" & Second & " [(builtin unConstrData) x]]",
        (if Allow_Map then "[(builtin unMapData) x]" else Bad), "[(builtin unListData) x]", Bad, Bad));

   ----------
   -- Walk --
   ----------
   function Walk (Step, Args : String; With_Integer : Boolean := False) return String is
     (Bind ("walk", "(lam self (lam xs " & (if With_Integer then "(lam n " & Step & ")" else Step) &
        "))", "[walk walk " & Args & "]"));

   ------------------
   -- Integer_Walk --
   ------------------
   function Integer_Walk (Combine, Initial : String) return String is
     (Walk (Branch (Null_List, "n",
             "[self self " & Tail & " [" & Combine & " n [(builtin unIData) " & Head & "]]]"),
            "[(builtin unListData) x] " & Initial, With_Integer => True));

   ------------
   -- Search --
   ------------
   function Search (Unique, Direct : Boolean) return String is
      Rest : constant String := (if Direct then "rest" else Tail);

      ------------
      -- Decide --
      ------------
      function Decide (Test, Yes, No : String) return String is
        (if Direct then "(case " & Test & " " & No & " " & Yes & ")" else Branch (Test, Yes, No));

      Again : constant String := "[self self " & Rest & (if Unique then " seen]" else "]");
      Hit : constant String :=
        (if Unique then Decide ("seen", False_Term, "[self self " & Rest & " " & True_Term & "]") else "item");
      Step : constant String := Decide ("[test item arg]", Hit, Again);
      Body_Term : constant String := (if Direct then
           "(case xs (lam item (lam rest " & Step & ")) " & (if Unique then "seen" else Bad) & ")"
         else Branch (Null_List, (if Unique then "seen" else Bad), Bind ("item", Head, Step)));
   begin
      return "(lam items (lam arg (lam test " &
        Bind ("walk", "(lam self (lam xs " & (if Unique then "(lam seen " & Body_Term & ")" else Body_Term) &
              "))", "[walk walk [(builtin unListData) items]" & (if Unique then " " & False_Term else "") & "]") & ")))";
   end Search;

   -------------------
   -- Fold_Integers --
   -------------------
   function Fold_Integers return String is
     ("(lam x (lam seed (lam combine " & Integer_Walk ("combine", "seed") & ")))");

   ----------------
   -- Fold_Range --
   ----------------
   function Fold_Range return String is
     ("(lam first (lam last (lam seed (lam combine " &
      Bind ("walk", "(lam self (lam i (lam acc " &
            Branch ("[(builtin lessThanInteger) last i]", "acc",
                    "[self self [(builtin addInteger) i " & One & "] [combine acc i]]") &
            ")))", "[walk walk first seed]") & "))))");

   --------------
   -- Find_Key --
   --------------
   function Find_Key (Map, Key, Found, Missing : String) return String is
     (Bind ("sought", Key, Walk (Branch (Null_List, Missing,
       Bind ("pair", Head, Branch ("[(builtin equalsData) [" & First & " pair] sought]",
         Bind ("found", "[" & Second & " pair]", Found), "[self self " & Tail & "]"))),
         "[(builtin unMapData) " & Map & "]")));

   ---------------------
   -- Indexed_Element --
   ---------------------
   function Indexed_Element (List, Index : String; Projection : String := "") return String is
      Item : constant String := (if Projection = "" then Head else "[" & Projection & " " & Head & "]");
      Get : constant String := Walk
        (Branch ("[(builtin equalsInteger) n " & Zero & "]", Item,
                 "[self self " & Tail & " [(builtin subtractInteger) n " & One & "]]"),
         List & " " & Index, With_Integer => True);
   begin
      return Require ("[(builtin lessThanEqualsInteger) " & Zero & " " & Index & "]", Get);
   end Indexed_Element;

   -------------------
   -- Projection_At --
   -------------------
   function Projection_At (Kind : Data_Operation; Index : Natural) return Projection is
      Result : Projection;

      ----------
      -- Open --
      ----------
      procedure Open (Operator : String) is
      begin
         Append (Result.Prefix, "[" & Operator & " ");
         Append (Result.Suffix, "]");
      end Open;
   begin
      if Kind in Map_Key_Op | Map_Value_Op then
         Open (if Kind = Map_Key_Op then First else Second);
      end if;
      Open ("(force (builtin headList))");
      if Index = 1 then
         Open ("(force (builtin tailList))");
      elsif Index > 1 then
         Open ("(force (builtin dropList)) (con integer" & Index'Image & ")");
      end if;
      case Kind is
         when Field_Op =>
            Open (Second);
            Open ("(builtin unConstrData)");
         when Map_Key_Op | Map_Value_Op =>
            Open ("(builtin unMapData)");
         when Element_Op =>
            --  The list-or-constructor discriminator uses x more than
            --  once, so keep one strict binding for the source expression.
            Open ("(lam x " & Items (False) & ")");
         when others =>
            raise Program_Error;
      end case;
      return Result;
   end Projection_At;

   ---------------
   -- Operation --
   ---------------
   function Operation (Kind : Data_Operation; Direct : Boolean := False) return String is
   begin
      case Kind is
         when Empty_List_Op => return "[(builtin listData) [(builtin mkNilData) (con unit ())]]";
         when Empty_Map_Op => return "[(builtin mapData) [(builtin mkNilPairData) (con unit ())]]";
         when Prepend_Op =>
            return "(lam x (lam xs [(builtin listData) [(force (builtin mkCons)) x [(builtin unListData) xs]]]))";
         when Prepend_Entry_Op =>
            return "(lam k (lam v (lam m [(builtin mapData) [(force (builtin mkCons)) " &
              "[(builtin mkPairData) k v] [(builtin unMapData) m]]])))";
         when Make_Constructor_Op =>
            return "(lam tag (lam xs [(builtin constrData) tag [(builtin unListData) xs]]))";
         when Integer_Data_Op => return "(builtin iData)";
         when Bytes_Data_Op => return "(builtin bData)";
         when As_Integer_Op => return "(builtin unIData)";
         when As_Bytes_Op => return "(builtin unBData)";
         when Kind_Op =>
            return "(lam x " & Choose ("x", Zero, One, "(con integer 2)", "(con integer 3)", "(con integer 4)") & ")";
         when Tag_Op =>
            return "(lam x [" & First & " [(builtin unConstrData) x]])";
         when Count_Op =>
            return "(lam x " & Walk
              (Branch (Null_List, "n", "[self self " & Tail & " [(builtin addInteger) n " & One & "]]"),
               Items (True) & " " & Zero, With_Integer => True) & ")";
         when Sum_Integers_Op =>
            return "(lam x " & Integer_Walk ("(builtin addInteger)", Zero) & ")";
         when Element_Op | Field_Op | Map_Key_Op | Map_Value_Op =>
            declare
               List : constant String := (if Kind = Element_Op then Items (False)
         elsif Kind = Field_Op then "[" & Second & " [(builtin unConstrData) x]]" else "[(builtin unMapData) x]");
               Projection : constant String :=
                 (case Kind is when Map_Key_Op => First, when Map_Value_Op => Second, when others => "");
            begin
               return "(lam x (lam y " & Indexed_Element (List, "y", Projection) & "))";
            end;
         when Has_Key_Op | Lookup_Op =>
            return "(lam x (lam y " & Find_Key ("x", "y",
              (if Kind = Has_Key_Op then True_Term else "found"),
              (if Kind = Has_Key_Op then False_Term else Bad)) & "))";
         when Contains_Op =>
            if Direct then
               return "(lam x (lam y " & Walk
                 ("(case xs (lam item (lam rest (case [(builtin equalsData) item y] [self self rest] " &
                  True_Term & "))) " & False_Term & ")", "[(builtin unListData) x]") & "))";
            end if;
            return "(lam x (lam y " & Walk (Branch (Null_List, False_Term,
              Branch ("[(builtin equalsData) " & Head & " y]", True_Term, "[self self " & Tail & "]")),
                "[(builtin unListData) x]") & "))";
         when Quantity_Op =>
            return "(lam x (lam y (lam z " &
              Find_Key ("x", "[(builtin bData) y]", Find_Key ("found", "[(builtin bData) z]",
                "[(builtin unIData) found]", Zero), Zero) & ")))";
      end case;
   end Operation;
end Compiler.Raw_Data;
