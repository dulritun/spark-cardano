--  SPDX-License-Identifier: Apache-2.0
--  Unit: Mixed_Record_Types (spec)
--  Abstract: Defines a datum with a signed 32-bit field and a ledger amount.

with Ada.Numerics.Big_Numbers.Big_Integers; use Ada.Numerics.Big_Numbers.Big_Integers;

package Mixed_Record_Types with SPARK_Mode is
   type Counted_Amount is record
      Count  : Integer;
      Amount : Big_Integer;
   end record;
end Mixed_Record_Types;
