--  SPDX-License-Identifier: Apache-2.0
--  Unit: Cardano.SHAKE (spec)
--  Abstract: Provides streaming FIPS 202 extendable-output functions.

with Interfaces;
with Cardano.Contexts;

package Cardano.SHAKE with SPARK_Mode is
   type Algorithm is (SHAKE128, SHAKE256);
   type Stream (Kind : Algorithm) is private
     with Default_Initial_Condition => not Reading (Stream);
   function Reading (State : Stream) return Boolean with Global => null;

   --  A newly declared stream accepts any number of message fragments.
   procedure Absorb (State : in out Stream; Data : Contexts.Bytes)
     with Global => null, Pre => not Reading (State), Post => not Reading (State);

   --  The first read finalizes the message, even for an empty result.
   --  Subsequent reads continue from the next output byte.
   procedure Squeeze (State : in out Stream; Data : out Contexts.Bytes)
     with Global => null, Post => Reading (State);
private
   type Matrix is array (0 .. 4, 0 .. 4) of Interfaces.Unsigned_64;
   type Stream (Kind : Algorithm) is record
      Lanes : Matrix := (others => (others => 0));
      Offset : Natural range 0 .. 167 := 0;
      Finalized : Boolean := False;
   end record;
end Cardano.SHAKE;
