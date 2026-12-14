--  SPDX-License-Identifier: Apache-2.0
--  Unit: Cardano.SHAKE (body)
--  Abstract: Implements Keccak-f[1600] and little-endian sponge I/O with
--    SHAKE domain separation and multi-rate padding.

with Interfaces; use Interfaces;

package body Cardano.SHAKE with SPARK_Mode is
   subtype Lane is Unsigned_64;
   Rate : constant array (Algorithm) of Positive := (SHAKE128 => 168, SHAKE256 => 136);
   Rotation : constant array (0 .. 4, 0 .. 4) of Natural :=
     ((0, 36, 3, 41, 18), (1, 44, 10, 45, 2), (62, 6, 43, 15, 61),
      (28, 55, 25, 21, 56), (27, 20, 39, 8, 14));
   Round_Constants : constant array (0 .. 23) of Lane :=
     (16#0000000000000001#, 16#0000000000008082#, 16#800000000000808A#,
      16#8000000080008000#, 16#000000000000808B#, 16#0000000080000001#,
      16#8000000080008081#, 16#8000000000008009#, 16#000000000000008A#,
      16#0000000000000088#, 16#0000000080008009#, 16#000000008000000A#,
      16#000000008000808B#, 16#800000000000008B#, 16#8000000000008089#,
      16#8000000000008003#, 16#8000000000008002#, 16#8000000000000080#,
      16#000000000000800A#, 16#800000008000000A#, 16#8000000080008081#,
      16#8000000000008080#, 16#0000000080000001#, 16#8000000080008008#);

   -------------
   -- Reading --
   -------------
   function Reading (State : Stream) return Boolean is (State.Finalized);

   -------------
   -- Permute --
   -------------
   procedure Permute (A : in out Matrix) is
      Parity : array (0 .. 4) of Lane;
      B : Matrix := (others => (others => 0));
      Correction : Lane;
   begin
      for RC of Round_Constants loop
         for X in 0 .. 4 loop
            Parity (X) := A (X, 0) xor A (X, 1) xor A (X, 2) xor A (X, 3) xor A (X, 4);
         end loop;
         --  Combine theta, rho and pi into a single pass.
         for X in 0 .. 4 loop
            Correction := Parity ((X + 4) mod 5) xor Rotate_Left (Parity ((X + 1) mod 5), 1);
            for Y in 0 .. 4 loop
               B (Y, (2 * X + 3 * Y) mod 5) :=
                 Rotate_Left (A (X, Y) xor Correction, Rotation (X, Y));
            end loop;
         end loop;
         --  Chi reads the entire original row before iota changes lane zero.
         for X in 0 .. 4 loop
            for Y in 0 .. 4 loop
               A (X, Y) := B (X, Y) xor ((not B ((X + 1) mod 5, Y)) and B ((X + 2) mod 5, Y));
            end loop;
         end loop;
         A (0, 0) := A (0, 0) xor RC;
      end loop;
   end Permute;

   ----------
   -- Mix --
   ----------
   procedure Mix (A : in out Matrix; Offset : Natural; Value : Unsigned_8)
     with Pre => Offset < 168
   is
      X : constant Natural := Offset / 8 mod 5;
      Y : constant Natural := Offset / 40;
   begin
      A (X, Y) := A (X, Y) xor Shift_Left (Lane (Value), 8 * (Offset mod 8));
   end Mix;

   -------------
   -- Advance --
   -------------
   procedure Advance (State : in out Stream)
     with Post => State.Finalized = State.Finalized'Old
   is
   begin
      if State.Offset + 1 >= Rate (State.Kind) then
         Permute (State.Lanes);
         State.Offset := 0;
      else
         State.Offset := State.Offset + 1;
      end if;
   end Advance;

   ------------
   -- Absorb --
   ------------
   procedure Absorb (State : in out Stream; Data : Contexts.Bytes) is
   begin
      for Value of Data loop
         pragma Loop_Invariant (not State.Finalized);
         Mix (State.Lanes, State.Offset, Value);
         Advance (State);
      end loop;
   end Absorb;

   -------------
   -- Squeeze --
   -------------
   procedure Squeeze (State : in out Stream; Data : out Contexts.Bytes) is
   begin
      if not State.Finalized then
         Mix (State.Lanes, State.Offset, 16#1F#);
         Mix (State.Lanes, Rate (State.Kind) - 1, 16#80#);
         Permute (State.Lanes);
         State.Offset := 0;
         State.Finalized := True;
      end if;
      for I in Data'Range loop
         pragma Loop_Invariant (State.Finalized);
         Data (I) := Unsigned_8
           (Shift_Right (State.Lanes (State.Offset / 8 mod 5, State.Offset / 40),
                         8 * (State.Offset mod 8)) and 255);
         Advance (State);
      end loop;
   end Squeeze;
end Cardano.SHAKE;
