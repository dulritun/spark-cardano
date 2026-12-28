--  SPDX-License-Identifier: Apache-2.0
--  Unit: Cardano.Data (spec)
--  Abstract: Provides structural access to Plutus Data, including constructors,
--    map entries, lists, arbitrary integers, byte strings and multi-asset values.

with Ada.Numerics.Big_Numbers.Big_Integers;
with Ada.Strings.Unbounded;
with Cardano.Contexts;

package Cardano.Data with SPARK_Mode is
   type Value is private;
   subtype Big_Integer is Ada.Numerics.Big_Numbers.Big_Integers.Valid_Big_Integer;
   function Integer_Data (Number : Big_Integer) return Value;
   function Bytes_Data (Content : Contexts.Bytes) return Value;
   function As_Integer (Item : Value) return Big_Integer;
   function As_Bytes (Item : Value) return Contexts.Bytes;
   --  Kind returns the Plutus chooseData ordinal: constructor 0, map 1,
   --  list 2, integer 3, bytes 4. Tag applies to constructors.
   function Kind (Item : Value) return Integer;
   function Tag (Item : Value) return Big_Integer;
   --  Count handles lists, maps and constructor fields. Indices start at zero.
   function Count (Item : Value) return Integer;
   --  Unlike Element, Field rejects a list even when the index exists.
   function Field (Item : Value; Index : Integer) return Value;
   function Element (Item : Value; Index : Integer) return Value;
   function Map_Key (Item : Value; Index : Integer) return Value;
   function Map_Value (Item : Value; Index : Integer) return Value;
   function Has_Key (Item, Key : Value) return Boolean;
   function Lookup (Item, Key : Value) return Value;
   function Contains (Item, Element : Value) return Boolean;
   --  Return the first match in list order. Raise Constraint_Error if absent.
   function Find
     (Items, Arg : Value;
      Test : not null access function (Item, Arg : Value) return Boolean) return Value;
   --  Stop on the second match. Both searches require a Data list.
   function Exactly_One
     (Items, Arg : Value;
      Test : not null access function (Item, Arg : Value) return Boolean) return Boolean;
   --  Sum a list of signed Plutus integers, starting at zero. A different
   --  Data kind for the list or any element raises Constraint_Error.
   function Sum_Integers (Item : Value) return Big_Integer;
   --  Visit integer items in list order. Return Initial for an empty list.
   --  The compiler binds Combine to a package expression function at build time.
   function Fold_Integers
     (Items : Value; Initial : Big_Integer;
      Combine : not null access function
        (Accumulator, Item : Ada.Numerics.Big_Numbers.Big_Integers.Big_Integer)
         return Ada.Numerics.Big_Numbers.Big_Integers.Big_Integer) return Big_Integer;
   --  Apply Combine in ascending order to each ledger integer in First .. Last.
   --  A reversed range returns Initial without invoking Combine.
   function Fold_Range
     (First, Last, Initial : Big_Integer;
      Combine : not null access function
        (Accumulator, Item : Ada.Numerics.Big_Numbers.Big_Integers.Big_Integer)
         return Ada.Numerics.Big_Numbers.Big_Integers.Big_Integer) return Big_Integer;
   --  Return zero for an absent policy or name, including the empty policy
   --  and empty name used for lovelace in a transaction output Value.
   function Quantity (Assets : Value; Policy, Name : Contexts.Bytes) return Big_Integer;
   --  Build ordered collections. Prepend_Entry preserves duplicate keys in
   --  the underlying Data map; Lookup and Quantity read the first matching key.
   function Empty_List return Value;
   function Empty_Map return Value;
   function Prepend (Item, Tail : Value) return Value;
   function Prepend_Entry (Key, Item, Tail : Value) return Value;
   function Make_Constructor (Number : Big_Integer; Fields : Value) return Value;
   function "=" (Left, Right : Value) return Boolean;

   --  Native clients construct canonical test data with these array helpers.
   type Sequence is array (Positive range <>) of Value;
   type Entry_Pair is record
      Key, Item : Value;
   end record;
   type Entries is array (Positive range <>) of Entry_Pair;
   function Constructor (Number : Big_Integer; Fields : Sequence) return Value;
   function List_Data (Items : Sequence) return Value;
   function Map_Data (Items : Entries) return Value;
private
   pragma SPARK_Mode (Off);
   type Value is record
      Encoding : Ada.Strings.Unbounded.Unbounded_String;
   end record;
end Cardano.Data;
