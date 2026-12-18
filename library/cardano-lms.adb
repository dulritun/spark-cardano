--  SPDX-License-Identifier: Apache-2.0
--  Unit: Cardano.LMS (body)
--  Abstract: Reconstructs the LM-OTS public key from 67 SHA-256 chains
--    and authenticates the leaf against a height-ten Merkle tree.

with Interfaces;
with Cardano.Crypto;

package body Cardano.LMS with SPARK_Mode is
   use type Contexts.Bytes;
   use type Interfaces.Unsigned_8;
   subtype Octet is Interfaces.Unsigned_8;
   subtype Digest is Crypto.Digest_256;
   subtype Identifier is Bytes (1 .. 16);
   subtype Raw_Key is Bytes (1 .. Public_Key_Size);
   subtype Raw_Signature is Bytes (1 .. Signature_Size);
   subtype Leaf_Index is Natural range 0 .. 1_023;
   subtype Node_Index is Natural range 0 .. 2_047;
   subtype Word is Bytes (1 .. 4);

   D_Pblc : constant Bytes := (16#80#, 16#80#);
   D_Mesg : constant Bytes := (16#81#, 16#81#);
   D_Leaf : constant Bytes := (16#82#, 16#82#);
   D_Intr : constant Bytes := (16#83#, 16#83#);

   ------------
   -- Encode --
   ------------
   function Encode (Node : Node_Index) return Word is
     (0, 0, Octet (Node / 256), Octet (Node mod 256));

   type Coefficients is array (0 .. 66) of Natural range 0 .. 15;

   ------------------
   -- Chain_Starts --
   ------------------
   function Chain_Starts (Hash : Digest) return Coefficients
     with Global => null
   is
      --  RFC 8554 section 4.4. For w=4, the checksum occupies the
      --  three high nibbles of a 16-bit field, most significant first.
      Starts : Coefficients := (others => 0);
      Sum    : Natural range 0 .. 960 := 0;
   begin
      for I in Hash'Range loop
         pragma Loop_Invariant (Sum <= 30 * (I - 1));
         declare
            High : constant Natural := Natural (Hash (I)) / 16;
            Low  : constant Natural := Natural (Hash (I)) mod 16;
         begin
            Starts (2 * I - 2) := High;
            Starts (2 * I - 1) := Low;
            Sum := Sum + (30 - High - Low);
         end;
      end loop;
      Starts (64) := Sum / 256;
      Starts (65) := Sum / 16 mod 16;
      Starts (66) := Sum mod 16;
      return Starts;
   end Chain_Starts;

   ------------------
   -- LM_OTS_Value --
   ------------------
   function LM_OTS_Value
     (Id : Identifier; Q : Leaf_Index; Message : Bytes; Sig : Raw_Signature)
      return Digest
     with Pre => Message'Length <= Positive'Last - 54
   is
      Prefix : constant Bytes := Id & Encode (Q);
      Starts : constant Coefficients :=
        Chain_Starts (Crypto.SHA2_256 (Prefix & D_Mesg & Sig (13 .. 44) & Message));
      Ends   : Bytes (1 .. 67 * 32) := (others => 0);
   begin
      --  Algorithm 4b. The first 44 signature bytes precede the y_i.
      for I in Starts'Range loop
         declare
            Offset : constant Natural := I * 32;
            Value  : Digest := Sig (45 + Offset .. 76 + Offset);
         begin
            for J in Starts (I) .. 14 loop
               Value := Crypto.SHA2_256
                 (Prefix & Bytes'(0, Octet (I), Octet (J)) & Value);
            end loop;
            Ends (Offset + 1 .. Offset + 32) := Value;
         end;
      end loop;
      return Crypto.SHA2_256 (Prefix & D_Pblc & Ends);
   end LM_OTS_Value;

   ---------------
   -- Tree_Root --
   ---------------
   function Tree_Root
     (Id : Identifier; Q : Leaf_Index; Candidate : Digest; Sig : Raw_Signature)
      return Digest
     with Global => null
   is
      Node  : Node_Index := 1_024 + Q;
      Value : Digest := Crypto.SHA2_256 (Id & Encode (Node) & D_Leaf & Candidate);
   begin
      --  Algorithm 6a. An odd node is the right child.
      for Level in 0 .. 9 loop
         declare
            Offset  : constant Natural := 2_192 + Level * 32;
            Sibling : constant Digest := Sig (Offset + 1 .. Offset + 32);
            Parent  : constant Node_Index := Node / 2;
            Prefix  : constant Bytes := Id & Encode (Parent) & D_Intr;
         begin
            if Node mod 2 = 1 then
               Value := Crypto.SHA2_256 (Prefix & Sibling & Value);
            else
               Value := Crypto.SHA2_256 (Prefix & Value & Sibling);
            end if;
            Node := Parent;
         end;
      end loop;
      return Value;
   end Tree_Root;

   ----------------
   -- Verify_LMS --
   ----------------
   function Verify_LMS (Key, Message, Signature : Bytes) return Integer is
   begin
      if Key'Length /= Public_Key_Size or else Signature'Length /= Signature_Size
        or else Message'Length > Positive'Last - 54
      then
         return -1;
      end if;
      declare
         Pk  : constant Raw_Key := Key;
         Sig : constant Raw_Signature := Signature;
         Id  : constant Identifier := Pk (13 .. 28);
         Q   : constant Integer := 256 * Integer (Sig (7)) + Integer (Sig (8));
      begin
         --  HSS level count, LMS type, LM-OTS type, no signed subordinate
         --  keys and a 10-bit q. Check before narrowing any untrusted word.
         if Pk (1 .. 12) /= (0, 0, 0, 1, 0, 0, 0, 6, 0, 0, 0, 3)
           or else Sig (1 .. 6) /= (0, 0, 0, 0, 0, 0)
           or else Q not in Leaf_Index
           or else Sig (9 .. 12) /= (0, 0, 0, 3)
           or else Sig (2_189 .. 2_192) /= (0, 0, 0, 6)
         then
            return -1;
         end if;
         declare
            Candidate : constant Digest := LM_OTS_Value (Id, Q, Message, Sig);
         begin
            return (if Tree_Root (Id, Q, Candidate, Sig) = Pk (29 .. 60) then Q else -1);
         end;
      end;
   end Verify_LMS;
end Cardano.LMS;
