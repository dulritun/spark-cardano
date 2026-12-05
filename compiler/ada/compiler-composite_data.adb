--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Composite_Data (body)
--  Abstract: Checks the active fields of nested records and variants and emits
--    guarded projections for Ada component selections.

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Compiler.Data_Decoding; use Compiler.Data_Decoding;

package body Compiler.Composite_Data is
   use IR;

   Tag  : constant String := "[(force (force (builtin fstPair))) pair]";
   Args : constant String := "[(force (force (builtin sndPair))) pair]";
   Unit_Term : constant String := "(con unit ())";

   function "+" (Text : String) return Unbounded_String renames To_Unbounded_String;

   ------------
   -- Suffix --
   ------------
   function Suffix (I : Natural) return String is
      Text : constant String := I'Image;
   begin
      return Text (2 .. Text'Last);
   end Suffix;

   ----------------
   -- Is_Ordinal --
   ----------------
   function Is_Ordinal (Index : Natural) return String is
     ("[(builtin equalsInteger) tag (con integer" & Index'Image & ")]");

   -----------------
   -- Record_Term --
   -----------------
   function Record_Term (P : Program; Body_Term : String) return String is
      Open, Close : Unbounded_String;

      --------------------
      -- Check_Children --
      --------------------
      function Check_Children (Parent : Positive; Active : Integer) return String is
         --------------
         -- Included --
         --------------
         function Included (N : Layout_Node) return Boolean is
           (N.Parent = Parent and then (N.When_Tag = -1 or else N.When_Tag = Active));
         Count : Natural := 0;
      begin
         for Node of P.Layout loop
            if Included (Node) then
               Count := Count + 1;
            end if;
         end loop;
         declare
            Names : Field_Names (1 .. Count);
            Checks : Unbounded_String := +Unit_Term;
         begin
            for I in reverse Parent + 1 .. P.Layout.Last_Index loop
               if Included (P.Layout (I)) then
                  Names (Count) := +("field" & Suffix (I));
                  Checks := +Bind ("checkedField", "[check" & Suffix (I) & " " &
                                   To_String (Names (Count)) & "]", To_String (Checks));
                  Count := Count - 1;
               end if;
            end loop;
            return Bind_Fields (Names, To_String (Checks));
         end;
      end Check_Children;

      ----------------
      -- Check_Node --
      ----------------
      function Check_Node (I : Positive) return String is
         Node : constant Layout_Node := P.Layout (I);
      begin
         if Node.Kind = Scalar_Field then
            if P.Symbols (Node.Symbol).Typ = Bytes_Type then
               return Bind ("checkedBytes", Checked_Bytes ("[(builtin unBData) input]",
                            Width_Of (P, Node.Symbol)), Unit_Term);
            end if;
            return Decode_Integer ("input", "number", Unit_Term, P.Symbols (Node.Symbol).Typ);
         end if;
         declare
            Branch : Unbounded_String := +Check_Children (I, -1);
         begin
            if Node.Kind = Variant_Field then
               --  Only alternatives with payloads need distinct branches.
               --  The default checks common fields for all other legal tags.
               for J in reverse I + 1 .. P.Layout.Last_Index loop
                  declare
                     Child : constant Layout_Node := P.Layout (J);
                  begin
                     if Child.Parent = I and then Child.When_Tag >= 0 and then
                       (for all K in I + 1 .. J - 1 => P.Layout (K).Parent /= I or else
                          P.Layout (K).When_Tag /= Child.When_Tag)
                     then
                        Branch := +("(force [(force (builtin ifThenElse)) " & Is_Ordinal (Child.When_Tag) &
                                    " (delay " & Check_Children (I, Child.When_Tag) & ") (delay " &
                                    To_String (Branch) & ")])");
                     end if;
                  end;
               end loop;
               declare
                  Count : constant Natural :=
                    (if P.Symbols (Node.Symbol).Typ = Bool_Type then 2 else P.Enum_Count);
               begin
                  Branch := +Require ("[(builtin lessThanEqualsInteger) (con integer 0) tag]",
                    Require ("[(builtin lessThanInteger) tag (con integer" & Count'Image & ")]",
                             To_String (Branch)));
               end;
            else
               Branch := +Require (Is_Ordinal (0), To_String (Branch));
            end if;
            return Bind ("pair", "[(builtin unConstrData) input]",
                         Bind ("tag", Tag, Bind ("xs", Args, To_String (Branch))));
         end;
      end Check_Node;

      ----------------
      -- Projection --
      ----------------
      function Projection (Index : Positive) return String is
         Leaf : constant Layout_Node := P.Layout (Index);
         Term : Unbounded_String;
         I    : Positive := Index;
      begin
         if Leaf.Kind = Variant_Field then
            Term := +Bind ("pair", "[(builtin unConstrData) projected]",
                           (if P.Symbols (Leaf.Symbol).Typ = Bool_Type then
                              "[(builtin equalsInteger) " & Tag & " (con integer 1)]" else Tag));
         elsif P.Symbols (Leaf.Symbol).Typ = Bytes_Type then
            Term := +"[(builtin unBData) projected]";
         else
            Term := +"[(builtin unIData) projected]";
         end if;
         --  Build the selection from the leaf towards the root. Guards use
         --  the parent's actual tag, so a sibling payload at the same field
         --  position cannot be mistaken for an inactive Ada component.
         while I > 1 loop
            declare
               Child : constant Layout_Node := P.Layout (I);
               List  : Unbounded_String := +Args;
               Value : Unbounded_String;
            begin
               for J in Child.Parent + 1 .. I - 1 loop
                  if P.Layout (J).Parent = Child.Parent and then
                    (P.Layout (J).When_Tag = -1 or else P.Layout (J).When_Tag = Child.When_Tag)
                  then
                     List := +("[(force (builtin tailList)) " & To_String (List) & "]");
                  end if;
               end loop;
               Value := +("[(force (builtin headList)) " & To_String (List) & "]");
               if Child.When_Tag >= 0 then
                  Value := +Bind ("tag", Tag, Require (Is_Ordinal (Child.When_Tag), To_String (Value)));
               end if;
               Term := +Bind ("projected", Bind ("pair", "[(builtin unConstrData) projected]",
                              To_String (Value)), To_String (Term));
               I := Child.Parent;
            end;
         end loop;
         return Bind ("projected", "datum", To_String (Term));
      end Projection;
   begin
      --  Bind one checker per component, with child checkers in scope when
      --  building their parent. Constructor alternatives share child checks.
      for I in reverse 1 .. P.Layout.Last_Index loop
         Append (Open, "[(lam check" & Suffix (I) & " ");
      end loop;
      Append (Open, "[(lam validated ");
      for I in 1 .. P.Layout.Last_Index loop
         if P.Layout (I).Symbol > 0 then
            Append (Open, "[(lam v" & Suffix (P.Layout (I).Symbol - 1) & " ");
         end if;
      end loop;
      for I in reverse 1 .. P.Layout.Last_Index loop
         if P.Layout (I).Symbol > 0 then
            Append (Close, ") (delay " & Projection (I) & ")]");
         end if;
      end loop;
      Append (Close, ") [check1 datum]]");
      for I in 1 .. P.Layout.Last_Index loop
         Append (Close, ") (lam input " & Check_Node (I) & ")]");
      end loop;
      return "(lam datum " & To_String (Open) & Body_Term & To_String (Close) & ")";
   end Record_Term;
end Compiler.Composite_Data;
