--  SPDX-License-Identifier: Apache-2.0
--  Unit: Cardano.ML_DSA_44 (body)
--  Abstract: Checks FIPS 204 encodings and reconstructs the ML-DSA-44
--    commitment using scalar number theoretic transforms and streaming SHAKE.

with Interfaces; use Interfaces;
with Cardano.SHAKE; use Cardano.SHAKE;

package body Cardano.ML_DSA_44 with SPARK_Mode is
   subtype Raw_Signature is Bytes (1 .. Signature_Size);
   Gamma_1        : constant := 2 ** 17;
   Beta           : constant := 78;
   Response_Count : constant := 4 * 256;
   Challenge_Size : constant := 32;
   Hint_Start     : constant := Challenge_Size + Response_Count * 18 / 8 + 1;
   Max_Hints      : constant := 80;
   subtype Signed_Response is Integer range 1 - Gamma_1 .. Gamma_1;

   --------------
   -- Response --
   --------------
   function Response (Sig : Raw_Signature; Index : Natural) return Signed_Response
     with Pre => Index < Response_Count
   is
      --  Each little-endian 18-bit field spans three consecutive bytes.
      First : constant Positive := Challenge_Size + 1 + Index * 18 / 8;
      Divisor : constant array (0 .. 3) of Positive := (1, 4, 16, 64);
      Window : constant Natural :=
        Natural (Sig (First)) + 256 * Natural (Sig (First + 1))
        + 65_536 * Natural (Sig (First + 2));
      Packed : constant Natural := Window / Divisor (Index mod 4) mod (2 ** 18);
   begin
      return Gamma_1 - Packed;
   end Response;

   -----------------
   -- Hints_Valid --
   -----------------
   function Hints_Valid (Sig : Raw_Signature) return Boolean is
      use type Interfaces.Unsigned_8;
      Used : Natural range 0 .. Max_Hints := 0;
   begin
      for Row in 0 .. 3 loop
         declare
            Limit : constant Natural := Natural (Sig (Hint_Start + Max_Hints + Row));
         begin
            if Limit < Used or else Limit > Max_Hints then
               return False;
            end if;
            for Position in Used + 1 .. Limit - 1 loop
               if Sig (Hint_Start + Position - 1) >= Sig (Hint_Start + Position) then
                  return False;
               end if;
            end loop;
            Used := Limit;
         end;
      end loop;
      return (for all I in Used .. Max_Hints - 1 => Sig (Hint_Start + I) = 0);
   end Hints_Valid;

   --------------------
   -- Encoding_Valid --
   --------------------
   function Encoding_Valid (Key, Signature : Bytes) return Boolean is
   begin
      if Key'Length /= Public_Key_Size or else Signature'Length /= Signature_Size then
         return False;
      end if;
      declare
         Sig : constant Raw_Signature := Signature;
      begin
         return Hints_Valid (Sig)
           and then (for all I in 0 .. Response_Count - 1 => abs Response (Sig, I) < Gamma_1 - Beta);
      end;
   end Encoding_Valid;

   Q : constant := 8_380_417;
   subtype Wide is Long_Long_Integer;
   subtype Coefficient is Wide range 0 .. Q - 1;
   subtype High_Part is Wide range 0 .. 43;
   subtype Index is Natural range 0 .. 255;
   type Polynomial is array (Index) of Coefficient;
   subtype Raw_Key is Bytes (1 .. Public_Key_Size);

   ------------
   -- Reduce --
   ------------
   function Reduce (Value : Wide) return Coefficient is (Value mod Q)
     with Post => Reduce'Result = Value mod Q;

   --  Powers of the primitive 512th root in bit-reversed order.
   -----------
   -- Roots --
   -----------
   function Roots return Polynomial is
      Table : Polynomial := (others => 0);
      Power : Coefficient := 1;
   begin
      for I in Index loop
         declare
            Reversed : Natural := 0;
            Bits : Natural := I;
         begin
            for J in 1 .. 8 loop
               Reversed := 2 * Reversed + Bits mod 2;
               Bits := Bits / 2;
            end loop;
            Table (Reversed) := Power;
            Power := Reduce (Power * 1753);
         end;
      end loop;
      return Table;
   end Roots;

   ---------------
   -- Transform --
   ---------------
   procedure Transform (A : in out Polynomial; Inverse : Boolean := False) is
      --  FIPS 204 Algorithms 41 and 42 traverse the same roots in opposite orders.
      Zeta : constant Polynomial := Roots;
      subtype Stage_Size is Positive range 1 .. 128;
      Widths : constant array (1 .. 8) of Stage_Size := (128, 64, 32, 16, 8, 4, 2, 1);
   begin
      for Stage in 1 .. 8 loop
         declare
            Width : constant Stage_Size := Widths (if Inverse then 9 - Stage else Stage);
            Blocks : constant Stage_Size := Widths (if Inverse then Stage else 9 - Stage);
         begin
            pragma Assert (Blocks * Width = 128);
            for Block in 0 .. Blocks - 1 loop
               declare
                  Root : constant Index :=
                    (if Inverse then 2 * Blocks - 1 - Block else Blocks + Block);
               begin
                  for J in 2 * Block * Width .. (2 * Block + 1) * Width - 1 loop
                     declare
                        Left : constant Coefficient := A (J);
                        Right : constant Coefficient := A (J + Width);
                        Product : constant Coefficient := Reduce (Zeta (Root) * Right);
                     begin
                        if Inverse then
                           A (J) := Reduce (Left + Right);
                           A (J + Width) := Reduce (Zeta (Root) * (Right - Left));
                        else
                           A (J) := Reduce (Left + Product);
                           A (J + Width) := Reduce (Left - Product);
                        end if;
                     end;
                  end loop;
               end;
            end loop;
         end;
      end loop;
      if Inverse then
         for Value of A loop
            --  Multiply by the inverse of 256 modulo Q.
            Value := Reduce (Value * 8_347_681);
         end loop;
      end if;
   end Transform;

   ---------------
   -- Challenge --
   ---------------
   function Challenge (Seed : Bytes) return Polynomial is
      State : Stream (SHAKE256);
      Signs : Bytes (1 .. 8);
      Draw : Bytes (1 .. 1);
      C : Polynomial := (others => 0);
   begin
      Absorb (State, Seed);
      Squeeze (State, Signs);
      for I in 217 .. 255 loop
         loop
            Squeeze (State, Draw);
            exit when Natural (Draw (1)) <= I;
         end loop;
         C (I) := C (Natural (Draw (1)));
         C (Natural (Draw (1))) :=
           (if (Shift_Right (Signs (1 + (I - 217) / 8), (I - 217) mod 8) and 1) = 0
            then 1 else Q - 1);
      end loop;
      Transform (C);
      return C;
   end Challenge;

   -----------------
   -- Add_Product --
   -----------------
   procedure Add_Product
     (Sum : in out Polynomial; Z : Polynomial; Seed : Bytes; Row, Column : Unsigned_8)
   is
      State : Stream (SHAKE128);
      Draw : Bytes (1 .. 3);
      Value : Natural;
   begin
      Absorb (State, Seed);
      Absorb (State, (1 => Column, 2 => Row));
      for I in Index loop
         loop
            Squeeze (State, Draw);
            Value := Natural (Draw (1)) + 256 * Natural (Draw (2))
              + 65_536 * Natural (Draw (3) and 127);
            exit when Value < Q;
         end loop;
         Sum (I) := Reduce (Sum (I) + Wide (Value) * Z (I));
      end loop;
   end Add_Product;

   ---------------
   -- High_Bits --
   ---------------
   function High_Bits (Value : Coefficient; Hint : Boolean) return High_Part is
      Alpha : constant := (Q - 1) / 44;
      Rounded : constant Wide := (Value + Alpha / 2 - 1) / Alpha;
      Low : constant Wide := Value - Rounded * Alpha - (if Rounded = 44 then 1 else 0);
   begin
      if not Hint then
         return Rounded mod 44;
      end if;
      return (Rounded + (if Low > 0 then 1 else -1)) mod 44;
   end High_Bits;

   ----------------------
   -- Verify_ML_DSA_44 --
   ----------------------
   function Verify_ML_DSA_44 (Key, Message, Signature : Bytes) return Boolean is
      PK : Raw_Key;
      Sig : Raw_Signature;
      Hash_Key, Hash_Message, Hash_Challenge : Stream (SHAKE256);
      Digest : Bytes (1 .. 64);
      Computed : Bytes (1 .. 32);
      Difference : Unsigned_8 := 0;
      Z : array (0 .. 3) of Polynomial := (others => (others => 0));
      C, Sum, T : Polynomial;
      Hint : Natural := 0;
   begin
      if Key'Length /= Public_Key_Size or else Signature'Length /= Signature_Size
        or else not Encoding_Valid (Key, Signature)
      then
         return False;
      end if;
      PK := Key;
      Sig := Signature;
      Absorb (Hash_Key, PK);
      Squeeze (Hash_Key, Digest);
      Absorb (Hash_Message, Digest);
      --  Pure domain separator and zero context length.
      Absorb (Hash_Message, (1 .. 2 => 0));
      Absorb (Hash_Message, Message);
      Squeeze (Hash_Message, Digest);
      Absorb (Hash_Challenge, Digest);
      C := Challenge (Sig (1 .. 32));
      for Column in Z'Range loop
         for I in Index loop
            Z (Column) (I) := Reduce (Wide (Response (Sig, Column * 256 + I)));
         end loop;
         Transform (Z (Column));
      end loop;
      for Row in 0 .. 3 loop
         pragma Loop_Invariant (not Reading (Hash_Challenge));
         Sum := (others => 0);
         for Column in Z'Range loop
            Add_Product (Sum, Z (Column), PK (1 .. 32), Unsigned_8 (Row), Unsigned_8 (Column));
         end loop;
         for I in Index loop
            declare
               Pos : constant Positive := 33 + Row * 320 + I * 10 / 8;
               Pair : constant Wide := Wide (PK (Pos)) + 256 * Wide (PK (Pos + 1));
               Divisors : constant array (0 .. 3) of Wide := (1, 4, 16, 64);
            begin
               T (I) := (Pair / Divisors (I mod 4) mod 1024) * 8192;
            end;
         end loop;
         Transform (T);
         for I in Index loop
            Sum (I) := Reduce (Sum (I) - T (I) * C (I));
         end loop;
         Transform (Sum, Inverse => True);
         declare
            Packed : Bytes (1 .. 192) := (others => 0);
            Limit : constant Natural := Natural (Sig (Hint_Start + Max_Hints + Row));
         begin
            for I in Index loop
               declare
                  Used : constant Boolean := Hint < Limit and then Hint < Max_Hints
                    and then Natural (Sig (Hint_Start + Hint)) = I;
                  High : constant Unsigned_8 := Unsigned_8 (High_Bits (Sum (I), Used));
                  Pos : constant Positive := 1 + I * 6 / 8;
                  Shift : constant Natural := I * 6 mod 8;
               begin
                  if Used then
                     Hint := Hint + 1;
                  end if;
                  Packed (Pos) := Packed (Pos) or Shift_Left (High, Shift);
                  if Shift > 2 then
                     Packed (Pos + 1) := Shift_Right (High, 8 - Shift);
                  end if;
               end;
            end loop;
            Absorb (Hash_Challenge, Packed);
         end;
      end loop;
      Squeeze (Hash_Challenge, Computed);
      for I in Computed'Range loop
         Difference := Difference or (Computed (I) xor Sig (I));
      end loop;
      return Difference = 0;
   end Verify_ML_DSA_44;
end Cardano.ML_DSA_44;
