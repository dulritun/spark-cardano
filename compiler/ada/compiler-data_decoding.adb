--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Data_Decoding (body)
--  Abstract: Emits strict UPLC decoding for ledger integers and Plutus Data
--    constructors.

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;

package body Compiler.Data_Decoding is
   ----------
   -- Bind --
   ----------
   function Bind (Name, Value, Continuation : String) return String is
     ("[(lam " & Name & " " & Continuation & ") " & Value & "]");

   --  UPLC application is strict. Delay both outcomes so a successful
   --  check never evaluates its error alternative.
   -------------
   -- Require --
   -------------
   function Require (Test, Continuation : String) return String is
     ("(force [(force (builtin ifThenElse)) " & Test &
      " (delay " & Continuation & ") (delay (error))])");

   function "+" (Name : String) return Unbounded_String renames To_Unbounded_String;

   -----------------
   -- Constructor --
   -----------------
   function Constructor
     (Value, Tag : String; Fields : Field_Names; Continuation : String) return String
   is
      --  Consume exactly one list cell for each field, binding the values the
      --  predicate uses. tailList fails on missing fields. nullList rejects
      --  trailing fields. Each new xs shadows the preceding list tail.
      Term : Unbounded_String :=
        +Require ("[(force (builtin nullList)) xs]", Continuation);
   begin
      for Name of reverse Fields loop
         Term := +Bind ("xs", "[(force (builtin tailList)) xs]", To_String (Term));
         if Length (Name) > 0 then
            Term := +Bind (To_String (Name), "[(force (builtin headList)) xs]",
                           To_String (Term));
         end if;
      end loop;
      return Bind
        ("pair", "[(builtin unConstrData) " & Value & "]",
         Require ("[(builtin equalsInteger) [(force (force (builtin fstPair))) pair]" &
                  " (con integer " & Tag & ")]",
                  Bind ("xs", "[(force (force (builtin sndPair))) pair]", To_String (Term))));
   end Constructor;

   --------------------
   -- Decode_Integer --
   --------------------
   function Decode_Integer
     (Data, Name, Continuation : String; Typ : IR.Scalar_Type) return String
   is
      use type IR.Scalar_Type;
   begin
      if Typ in IR.Ledger_Type | IR.Enum_Type then
         return Bind (Name, "[(builtin unIData) " & Data & "]", Continuation);
      end if;
      return Bind
        (Name, "[(builtin unIData) " & Data & "]",
         Require ("[(builtin lessThanEqualsInteger) (con integer -2147483648) " & Name & "]",
                  Require ("[(builtin lessThanEqualsInteger) " & Name &
                           " (con integer 2147483647)]", Continuation)));
   end Decode_Integer;
end Compiler.Data_Decoding;
