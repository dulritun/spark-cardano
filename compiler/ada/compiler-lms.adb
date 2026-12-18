--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.LMS (body)
--  Abstract: Specialize LM-OTS W4 and the ten LMS authentication levels.
--    The generated term uses protocol 11 case on Bool and ordinary V3 builtins.

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;

package body Compiler.LMS is
   Hex : constant String (1 .. 16) := "0123456789abcdef";

   ------------
   -- Number --
   ------------
   function Number (N : Natural) return String is
      Image : constant String := N'Image;
   begin
      return Image (2 .. Image'Last);
   end Number;

   -----------
   -- Chain --
   -----------
   --  Return the chain value at round Limit - 1 for digits in [First, Limit).
   --  In the lower half the recursive result needs the shared suffix of
   --  hashes starting at Middle - 1. In the upper half it is already done.
   --  A case evaluates just the selected arm. False precedes True.
   function Chain (First, Limit : Natural; Has_Prefix : Boolean) return String is
      Middle : constant Natural := (First + Limit) / 2;
      Lower : Unbounded_String;
   begin
      if Limit = First + 1 then
         return "[takeY x]";
      end if;
      Lower := To_Unbounded_String (Chain (First, Middle, True));
      for J in Middle - 1 .. Limit - 2 loop
         Lower := "[(builtin sha2_256) [prefix [round" & Number (J) & " " & Lower & "]]]";
      end loop;
      if not Has_Prefix then
         --  Bind an append partially applied to I || q || u16(i).
         Lower := "[(lam prefix " & Lower & ") [(builtin appendByteString) [withId [takeI x]]]]";
      end if;
      return "(case [ge" & Number (Middle) & " x] " & To_String (Lower) & " " &
        Chain (Middle, Limit, Has_Prefix) & ")";
   end Chain;

   -------------
   -- Streams --
   -------------
   --  Lay out the 67 independent inputs as a single window at stride 32.
   --  The 63-byte digit period, weighted population count and counter period
   --  follow cardanochest's one-stride and marker-byte entries on improve.blue.
   function Streams return String is
      --  The 0x55 mask leaves alternate bits once or twice. Copy four
      --  times and mask three copies with 0x33 for weights 1, 2, 4, 8.
      Checksum : constant String :=
        "[(builtin integerToByteString) (con bool True) (con integer 2) " &
        "[(builtin countSetBits) [(builtin complementByteString) " &
        "[(builtin orByteString) (con bool True) [(builtin replicateByte) (con integer 192) (con integer 51)] " &
        "[quad [(builtin orByteString) (con bool True) [(builtin replicateByte) (con integer 32) " &
        "(con integer 85)] [twice digest]]]]]]]";
      --  Byte 32*i modulo 63 alternates the original and shifted nibbles.
      --  The last message nibble precedes the three checksum nibbles.
      Tail : constant String :=
        "[expand [(builtin orByteString) (con bool True) " & Checksum &
        " [(builtin shiftByteString) digest (con integer 252)]]]";
      --  Byte 23 + 32*i modulo 255 is 23 + floor(i/8) + 32*(i mod 8).
      --  Long division of repeated 08 by 255 generates exactly i there.
      Counters : constant String :=
        "[quad [quad [(builtin integerToByteString) (con bool True) (con integer 255) " &
        "[(builtin divideInteger) [(builtin byteStringToInteger) (con bool True) " &
        "[(builtin replicateByte) (con integer 232) (con integer 8)]] (con integer 255)]]]]";
   begin
      return "[(builtin appendByteString) [(builtin appendByteString) [(builtin appendByteString) " &
        "[quad [quad [expand digest]]] " & Tail & "] sig] " & Counters & "]";
   end Streams;

   --------------------
   -- Authentication --
   --------------------
   --  The node number starts at 1024 + q. Its low bit selects the child
   --  order by rotating a 64-byte pair by a multiple of 256 bits.
   function Authentication return String is
      Level : constant String :=
        "(lam next (lam node (lam data (lam path (case (constr 0 " &
        "[(builtin shiftByteString) node (con integer -1)] " &
        "[internal [(builtin rotateByteString) [(builtin appendByteString) " &
        "[(builtin sha2_256) [(builtin appendByteString) [withI node] data]] [head path]] " &
        "[(builtin multiplyInteger) (con integer 256) [(builtin indexByteString) node (con integer 3)]]]] " &
        "[advance path]) next)))))";
      --  The residual 16 bytes are LMS type, OTS type, HSS count and q.
      --  Shifting right 10 bits drops precisely the allowed leaf bits.
      Finish : constant String :=
        "(lam n (lam d (lam headers (case [(builtin equalsByteString) " &
        "[(builtin appendByteString) [(builtin shiftByteString) headers (con integer -10)] key] " &
        "[(builtin appendByteString) (con bytestring #000000000180000000c0000000000000000000010000000600000003) " &
        "[withI [(builtin sha2_256) [(builtin appendByteString) [withI n] d]]]]] " &
        "(con integer -1) [(builtin byteStringToInteger) (con bool True) q]))))";
      Leaf : constant String :=
        "[(builtin appendByteString) (con bytestring #8282) [(builtin sha2_256) " &
        "[(builtin appendByteString) [(builtin appendByteString) iq (con bytestring #8080)] " &
        "[[five block [step run]] " & Streams & "]]]]";
      Path : constant String :=
        "[(builtin appendByteString) [(builtin rotateByteString) " &
        "[(builtin sliceByteString) (con integer 2188) (con integer 324) sig] (con integer 32)] " &
        "[(builtin rotateByteString) [(builtin sliceByteString) (con integer 0) (con integer 12) sig] " &
        "(con integer -32)]]";
   begin
      return "[(lam levels (case (constr 0 [levels " & Finish &
        "] [(builtin writeBits) q (con (list integer) [10]) (con bool True)] " &
        Leaf & " " & Path & ") levels)) [five " & Level & "]]";
   end Authentication;

   --------------
   -- Verifier --
   --------------
   function Verifier return String is
      Names, Values, Closers : Unbounded_String;
      Term, Endings : Unbounded_String;

      -----------
      -- Share --
      -----------
      --  Independent constants and partial applications share one closure.
      procedure Share (Name, Value : String) is
      begin
         Append (Names, "(lam " & Name & " ");
         Append (Values, " " & Value);
         Append (Closers, ")");
      end Share;

      ----------
      -- Bind --
      ----------
      procedure Bind (Name, Value : String) is
      begin
         Append (Term, "[(lam " & Name & " ");
         Endings := ") " & Value & "]" & Endings;
      end Bind;
   begin
      for I in 1 .. 15 loop
         Share ("ge" & Number (I),
                "[(builtin lessThanEqualsByteString) (con bytestring #" & Hex (I + 1) & "0)]");
         Share ("round" & Number (I - 1),
                "[(builtin appendByteString) (con bytestring #0" & Hex (I) & ")]");
      end loop;
      Share ("takeY", "[(builtin sliceByteString) (con integer 2186) (con integer 32)]");
      Share ("takeI", "[(builtin sliceByteString) (con integer 4677) (con integer 1)]");
      Share ("advance", "[(builtin sliceByteString) (con integer 32) (con integer 4998)]");
      Share ("head", "[(builtin sliceByteString) (con integer 0) (con integer 32)]");
      Share ("internal", "[(builtin appendByteString) (con bytestring #8383)]");
      Share ("five", "(lam f (lam v [f [f [f [f [f v]]]]]))");
      Share ("twice", "(lam b [(builtin appendByteString) b b])");
      Share ("q", "[(builtin sliceByteString) (con integer 4) (con integer 4) sig]");
      Share ("withI", "[(builtin appendByteString) [(builtin sliceByteString) " &
             "(con integer 12) (con integer 16) key]]");

      Bind ("iq", "[withI q]");
      Bind ("withId", "[(builtin appendByteString) [(builtin appendByteString) iq (con bytestring #00)]]");
      Bind ("digest", "[(builtin sha2_256) [(builtin appendByteString) [(builtin appendByteString) " &
            "[(builtin appendByteString) iq (con bytestring #8181)] [(builtin sliceByteString) " &
            "(con integer 12) (con integer 32) sig]] message]]");
      Bind ("quad", "(lam g [twice [twice g]])");
      Bind ("expand", "(lam b [twice [(builtin sliceByteString) (con integer 0) (con integer 63) " &
            "[(builtin appendByteString) b [(builtin shiftByteString) b (con integer 4)]]]])");
      --  Five eleven-chain runs, followed by one run extended to twelve.
      --  At most eleven chains remain after advancing. 4678 + 10*32 = 4998.
      Bind ("step", "(lam next (lam x [(builtin appendByteString) " & Chain (0, 16, False) &
            " [next [advance x]]]))");
      Bind ("steps", "[five step]");
      Bind ("run", "[steps [steps [step (lam unused (con bytestring #))]]]");
      Bind ("block", "(lam next (lam w [(builtin appendByteString) [run w] " &
            "[next [(builtin sliceByteString) (con integer 352) (con integer 6438) w]]]))");

      return "(lam key (lam message (lam sig " &
        "(case [(builtin equalsInteger) (con integer 60) [(builtin lengthOfByteString) key]] (con integer -1) " &
        "(case [(builtin equalsInteger) (con integer 2512) [(builtin lengthOfByteString) sig]] (con integer -1) " &
        "(case (constr 0" & To_String (Values) & ") " & To_String (Names) &
        To_String (Term) & Authentication & To_String (Endings) & To_String (Closers) & "))))))";
   end Verifier;
end Compiler.LMS;
