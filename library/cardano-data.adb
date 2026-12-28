--  SPDX-License-Identifier: Apache-2.0
--  Unit: Cardano.Data (body)
--  Abstract: Represents immutable native Data as length-framed children.
--    Compound children retain their order and byte strings retain every octet.

with Ada.Strings.Fixed;
with Interfaces;

package body Cardano.Data with SPARK_Mode => Off is
   use Ada.Strings.Unbounded;
   package Big renames Ada.Numerics.Big_Numbers.Big_Integers;

   ---------
   -- "=" --
   ---------
   function "=" (Left, Right : Value) return Boolean is (Left.Encoding = Right.Encoding);

   -------------
   -- Encoded --
   -------------
   function Encoded (S : String) return Value is ((Encoding => To_Unbounded_String (S)));

   ------------------
   -- Integer_Data --
   ------------------
   function Integer_Data (Number : Big_Integer) return Value is
     (Encoded ("i" & Big.To_String (Number)));

   ----------------
   -- Bytes_Data --
   ----------------
   function Bytes_Data (Content : Contexts.Bytes) return Value is
      S : String (1 .. Content'Length);
   begin
      for N in S'Range loop
         S (N) := Character'Val (Content (Content'First + (N - 1)));
      end loop;
      return Encoded ("b" & S);
   end Bytes_Data;

   ----------
   -- Kind --
   ----------
   function Kind (Item : Value) return Integer is
   begin
      case Element (Item.Encoding, 1) is
         when 'c' => return 0;
         when 'm' => return 1;
         when 'l' => return 2;
         when 'i' => return 3;
         when 'b' => return 4;
         when others => raise Constraint_Error;
      end case;
   end Kind;

   ----------------
   -- As_Integer --
   ----------------
   function As_Integer (Item : Value) return Big_Integer is
   begin
      if Kind (Item) /= 3 then
         raise Constraint_Error;
      end if;
      return Big.From_String (Slice (Item.Encoding, 2, Length (Item.Encoding)));
   end As_Integer;

   --------------
   -- As_Bytes --
   --------------
   function As_Bytes (Item : Value) return Contexts.Bytes is
   begin
      if Kind (Item) /= 4 then
         raise Constraint_Error;
      end if;
      return Result : Contexts.Bytes (1 .. Length (Item.Encoding) - 1) do
         for I in Result'Range loop
            Result (I) := Interfaces.Unsigned_8 (Character'Pos (Element (Item.Encoding, I + 1)));
         end loop;
      end return;
   end As_Bytes;

   ------------------
   -- Append_Child --
   ------------------
   procedure Append_Child (Item : in out Value; Child : Value) is
      Size : constant Natural := Length (Child.Encoding);
   begin
      if Size = 0 then
         raise Constraint_Error with "uninitialized Plutus Data";
      end if;
      Append (Item.Encoding, Ada.Strings.Fixed.Trim (Size'Image, Ada.Strings.Both) & ":");
      Append (Item.Encoding, Child.Encoding);
   end Append_Child;

   ----------------
   -- Empty_List --
   ----------------
   function Empty_List return Value is (Encoded ("l"));

   ---------------
   -- Empty_Map --
   ---------------
   function Empty_Map return Value is (Encoded ("m"));

   -------------
   -- Prepend --
   -------------
   function Prepend (Item, Tail : Value) return Value is
   begin
      if Kind (Tail) /= 2 then
         raise Constraint_Error;
      end if;
      return Result : Value := Empty_List do
         Append_Child (Result, Item);
         Append (Result.Encoding, Slice (Tail.Encoding, 2, Length (Tail.Encoding)));
      end return;
   end Prepend;

   -------------------
   -- Prepend_Entry --
   -------------------
   function Prepend_Entry (Key, Item, Tail : Value) return Value is
   begin
      if Kind (Tail) /= 1 then
         raise Constraint_Error;
      end if;
      return Result : Value := Empty_Map do
         Append_Child (Result, Key);
         Append_Child (Result, Item);
         Append (Result.Encoding, Slice (Tail.Encoding, 2, Length (Tail.Encoding)));
      end return;
   end Prepend_Entry;

   ----------------------
   -- Make_Constructor --
   ----------------------
   function Make_Constructor (Number : Big_Integer; Fields : Value) return Value is
   begin
      if Kind (Fields) /= 2 then
         raise Constraint_Error;
      end if;
      return Encoded ("c" & Big.To_String (Number) & ":" & Slice (Fields.Encoding, 2, Length (Fields.Encoding)));
   end Make_Constructor;

   -----------------
   -- Constructor --
   -----------------
   function Constructor (Number : Big_Integer; Fields : Sequence) return Value is
   begin
      return Result : Value := Encoded ("c" & Big.To_String (Number) & ":") do
         for Child of Fields loop
            Append_Child (Result, Child);
         end loop;
      end return;
   end Constructor;

   ---------------
   -- List_Data --
   ---------------
   function List_Data (Items : Sequence) return Value is
   begin
      return Result : Value := Encoded ("l") do
         for Child of Items loop
            Append_Child (Result, Child);
         end loop;
      end return;
   end List_Data;

   --------------
   -- Map_Data --
   --------------
   function Map_Data (Items : Entries) return Value is
   begin
      return Result : Value := Encoded ("m") do
         for Pair of Items loop
            Append_Child (Result, Pair.Key);
            Append_Child (Result, Pair.Item);
         end loop;
      end return;
   end Map_Data;

   -----------
   -- Start --
   -----------
   function Start (Item : Value) return Positive is
   begin
      case Kind (Item) is
         when 0 => return Index (Item.Encoding, ":") + 1;
         when 1 | 2 => return 2;
         when others => raise Constraint_Error;
      end case;
   end Start;

   ---------
   -- Tag --
   ---------
   function Tag (Item : Value) return Big_Integer is
   begin
      if Kind (Item) /= 0 then
         raise Constraint_Error;
      end if;
      return Big.From_String (Slice (Item.Encoding, 2, Start (Item) - 2));
   end Tag;

   -----------
   -- Child --
   -----------
   procedure Child (Item : Value; Position : in out Positive; Found : out Value) is
      Colon : constant Natural := Index (Item.Encoding, ":", Position);
      Size : constant Positive := Positive'Value (Slice (Item.Encoding, Position, Colon - 1));
   begin
      Found := Encoded (Slice (Item.Encoding, Colon + 1, Colon + Size));
      Position := Colon + Size + 1;
   end Child;

   -----------
   -- Count --
   -----------
   function Count (Item : Value) return Integer is
      Position : Positive := Start (Item);
      Size : Natural := 0;
      Ignore : Value;
   begin
      while Position <= Length (Item.Encoding) loop
         Child (Item, Position, Ignore);
         Size := Size + 1;
      end loop;
      return (if Kind (Item) = 1 then Size / 2 else Size);
   end Count;

   --------------
   -- At_Index --
   --------------
   function At_Index (Item : Value; Index : Integer; Is_Map, Second : Boolean) return Value is
      Position : Positive := Start (Item);
      Found : Value;
   begin
      if (Kind (Item) = 1) /= Is_Map or else Index < 0 then
         raise Constraint_Error;
      end if;
      for I in 0 .. Index loop
         Child (Item, Position, Found);
         if Is_Map and then (I < Index or else Second) then
            Child (Item, Position, Found);
         end if;
      end loop;
      return Found;
   end At_Index;

   -----------
   -- Field --
   -----------
   function Field (Item : Value; Index : Integer) return Value is
   begin
      if Kind (Item) /= 0 then
         raise Constraint_Error;
      end if;
      return Element (Item, Index);
   end Field;

   -------------
   -- Element --
   -------------
   function Element (Item : Value; Index : Integer) return Value is (At_Index (Item, Index, False, False));
   -------------
   -- Map_Key --
   -------------
   function Map_Key (Item : Value; Index : Integer) return Value is (At_Index (Item, Index, True, False));
   ---------------
   -- Map_Value --
   ---------------
   function Map_Value (Item : Value; Index : Integer) return Value is (At_Index (Item, Index, True, True));

   ----------
   -- Find --
   ----------
   function Find (Item, Key : Value; Found : out Value) return Boolean is
      Position : Positive := Start (Item);
      Candidate : Value;
   begin
      if Kind (Item) /= 1 then
         raise Constraint_Error;
      end if;
      while Position <= Length (Item.Encoding) loop
         Child (Item, Position, Candidate);
         Child (Item, Position, Found);
         if Candidate = Key then
            return True;
         end if;
      end loop;
      return False;
   end Find;

   -------------
   -- Has_Key --
   -------------
   function Has_Key (Item, Key : Value) return Boolean is
      Found : Value;
   begin
      return Find (Item, Key, Found);
   end Has_Key;

   ------------
   -- Lookup --
   ------------
   function Lookup (Item, Key : Value) return Value is
      Found : Value;
   begin
      if not Find (Item, Key, Found) then
         raise Constraint_Error with "missing Plutus map key";
      end if;
      return Found;
   end Lookup;

   --------------
   -- Contains --
   --------------
   function Contains (Item, Element : Value) return Boolean is
      Position : Positive := Start (Item);
      Candidate : Value;
   begin
      if Kind (Item) /= 2 then
         raise Constraint_Error;
      end if;
      while Position <= Length (Item.Encoding) loop
         Child (Item, Position, Candidate);
         if Element = Candidate then
            return True;
         end if;
      end loop;
      return False;
   end Contains;

   ----------
   -- Find --
   ----------
   function Find
     (Items, Arg : Value;
      Test : not null access function (Item, Arg : Value) return Boolean) return Value
   is
      Position : Positive := Start (Items);
      Candidate : Value;
   begin
      if Kind (Items) /= 2 then
         raise Constraint_Error;
      end if;
      while Position <= Length (Items.Encoding) loop
         Child (Items, Position, Candidate);
         if Test (Candidate, Arg) then
            return Candidate;
         end if;
      end loop;
      raise Constraint_Error;
   end Find;

   -----------------
   -- Exactly_One --
   -----------------
   function Exactly_One
     (Items, Arg : Value;
      Test : not null access function (Item, Arg : Value) return Boolean) return Boolean
   is
      Position : Positive := Start (Items);
      Candidate : Value;
      Seen : Boolean := False;
   begin
      if Kind (Items) /= 2 then
         raise Constraint_Error;
      end if;
      while Position <= Length (Items.Encoding) loop
         Child (Items, Position, Candidate);
         if Test (Candidate, Arg) then
            if Seen then
               return False;
            end if;
            Seen := True;
         end if;
      end loop;
      return Seen;
   end Exactly_One;

   -------------------
   -- Fold_Integers --
   -------------------
   function Fold_Integers
     (Items : Value; Initial : Big_Integer;
      Combine : not null access function
        (Accumulator, Item : Big.Big_Integer) return Big.Big_Integer) return Big_Integer
   is
      Position : Positive := 2;
      Element  : Value;
      Result   : Big_Integer := Initial;
   begin
      if Kind (Items) /= 2 then
         raise Constraint_Error with "expected a Plutus Data list";
      end if;
      while Position <= Length (Items.Encoding) loop
         Child (Items, Position, Element);
         Result := Combine (Result, As_Integer (Element));
      end loop;
      return Result;
   end Fold_Integers;

   ----------------
   -- Fold_Range --
   ----------------
   function Fold_Range
     (First, Last, Initial : Big_Integer;
      Combine : not null access function
        (Accumulator, Item : Big.Big_Integer) return Big.Big_Integer) return Big_Integer
   is
      use type Big.Big_Integer;
      Index : Big_Integer := First;
      Result : Big_Integer := Initial;
   begin
      while Index <= Last loop
         Result := Combine (Result, Index);
         Index := Index + 1;
      end loop;
      return Result;
   end Fold_Range;

   ------------------
   -- Sum_Integers --
   ------------------
   function Sum_Integers (Item : Value) return Big_Integer is
      use type Big.Big_Integer;

      ---------
      -- Add --
      ---------
      function Add (Accumulator, Item : Big.Big_Integer) return Big.Big_Integer is
        (Accumulator + Item);
   begin
      return Fold_Integers (Item, 0, Add'Access);
   end Sum_Integers;

   --------------
   -- Quantity --
   --------------
   function Quantity (Assets : Value; Policy, Name : Contexts.Bytes) return Big_Integer is
      Names, Amount : Value;
   begin
      if Find (Assets, Bytes_Data (Policy), Names) and then Find (Names, Bytes_Data (Name), Amount) then
         return As_Integer (Amount);
      end if;
      return Big.To_Big_Integer (0);
   end Quantity;
end Cardano.Data;
