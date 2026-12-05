--  SPDX-License-Identifier: Apache-2.0
--  Unit: Action_Matches (body)
--  Abstract: Demonstrates typed action dispatch against two example datum values.

with Escrow_Types;

--------------------
-- Action_Matches --
--------------------
function Action_Matches (Datum : Integer; Action : Escrow_Types.Escrow_Action)
  return Boolean
  with SPARK_Mode
is
begin
   return (case Action is
              when Escrow_Types.Refund  => Datum = 9,
              when Escrow_Types.Release => Datum = 7);
end Action_Matches;
