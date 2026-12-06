--  SPDX-License-Identifier: Apache-2.0
--  Unit: Inspect_Assets (body)
--  Abstract: Read a map of policy IDs to asset names and quantities from a
--    datum. Check the named asset amount against a raw integer redeemer.

with Ada.Numerics.Big_Numbers.Big_Integers; use Ada.Numerics.Big_Numbers.Big_Integers;
with Cardano.Data; use type Cardano.Data.Value;

--------------------
-- Inspect_Assets --
--------------------
function Inspect_Assets (Datum, Redeemer : Cardano.Data.Value) return Boolean
  with SPARK_Mode
is
   Assets : constant Cardano.Data.Value := Cardano.Data.Element (Datum, 0);
   Names  : constant Cardano.Data.Value := Cardano.Data.Element (Datum, 1);
   Policy : constant Cardano.Data.Value := Cardano.Data.Element (Names, 0);
   Name   : constant Cardano.Data.Value := Cardano.Data.Element (Names, 1);
   Tokens : constant Cardano.Data.Value := Cardano.Data.Lookup (Assets, Policy);
begin
   return Cardano.Data.Tag (Datum) = 4 and then Cardano.Data.Count (Datum) = 2
     and then Cardano.Data.Count (Names) = 2 and then Cardano.Data.Has_Key (Tokens, Name)
     and then Cardano.Data.Contains (Names, Name)
     and then Names = Cardano.Data.Prepend (Policy, Cardano.Data.Prepend (Name, Cardano.Data.Empty_List))
     and then Datum = Cardano.Data.Make_Constructor
       (4, Cardano.Data.Prepend (Assets, Cardano.Data.Prepend (Names, Cardano.Data.Empty_List)))
     and then Cardano.Data.Map_Value (Cardano.Data.Prepend_Entry (Policy, Tokens, Cardano.Data.Empty_Map), 0) = Tokens
     and then Cardano.Data.Map_Key (Cardano.Data.Prepend_Entry (Policy, Tokens, Cardano.Data.Empty_Map), 0) = Policy
     and then Redeemer = Cardano.Data.Integer_Data
       (Cardano.Data.Quantity (Assets, Cardano.Data.As_Bytes (Policy), Cardano.Data.As_Bytes (Name)));
end Inspect_Assets;
