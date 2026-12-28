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
   -- Bind_Fields --
   -----------------
   function Bind_Fields (Fields : Field_Names; Continuation : String; Direct : Boolean := False) return String is
      --  Consume exactly one list cell for each field, binding the values the
      --  predicate uses. tailList fails on missing fields. nullList rejects
      --  trailing fields. Each new xs shadows the preceding list tail.
      Term : Unbounded_String :=
        +Require ("[(force (builtin nullList)) xs]", Continuation);
   begin
      if Direct then
         Term := +("(case xs (error) " & Continuation & ")");
         for Name of reverse Fields loop
            Term := +("(case xs (lam " & (if Length (Name) = 0 then "ignored" else To_String (Name)) &
                      " (lam xs " & To_String (Term) & ")) (error))");
         end loop;
         return To_String (Term);
      end if;
      for Name of reverse Fields loop
         Term := +Bind ("xs", "[(force (builtin tailList)) xs]", To_String (Term));
         if Length (Name) > 0 then
            Term := +Bind (To_String (Name), "[(force (builtin headList)) xs]",
                           To_String (Term));
         end if;
      end loop;
      return To_String (Term);
   end Bind_Fields;

   -----------------
   -- Constructor --
   -----------------
   function Constructor
     (Value, Tag : String; Fields : Field_Names; Continuation : String; Direct : Boolean := False) return String is
   begin
      if Direct then
         return "(case [(builtin unConstrData) " & Value & "] (lam ctorTag (lam xs " &
           "(case [(builtin equalsInteger) ctorTag (con integer " & Tag & ")] (error) " &
           Bind_Fields (Fields, Continuation, True) & "))))";
      end if;
      return Bind
        ("pair", "[(builtin unConstrData) " & Value & "]",
         Require ("[(builtin equalsInteger) [(force (force (builtin fstPair))) pair]" &
                  " (con integer " & Tag & ")]",
                  Bind ("xs", "[(force (force (builtin sndPair))) pair]", Bind_Fields (Fields, Continuation))));
   end Constructor;

   -------------------
   -- Checked_Bytes --
   -------------------
   function Checked_Bytes (Value : String; Width : IR.Byte_Width) return String is
      --  The predefined index subtype Positive permits lengths 0 .. Integer'Last.
      Bound : constant Natural := (if Width < 0 then Integer'Last else Width);
      Op    : constant String := (if Width < 0 then "lessThanEqualsInteger" else "equalsInteger");
   begin
      return Bind ("bytes", Value, Require
        ("[(builtin " & Op & ") [(builtin lengthOfByteString) bytes] (con integer" & Bound'Image & ")]",
         "bytes"));
   end Checked_Bytes;

   ------------------------------
   -- Checked_Output_Reference --
   ------------------------------
   function Checked_Output_Reference (Value : String) return String is
      In_Range : constant String :=
        Require ("[(builtin lessThanEqualsInteger) (con integer 0) index]",
          Require ("[(builtin lessThanEqualsInteger) index (con integer 65535)]", "checkedRef"));
   begin
      return Bind ("checkedRef", Value,
        Constructor ("checkedRef", "0", (+"hashData", +"indexData"),
          Bind ("hash", Checked_Bytes ("[(builtin unBData) hashData]", 32),
            Bind ("index", "[(builtin unIData) indexData]", In_Range))));
   end Checked_Output_Reference;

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
