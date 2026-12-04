--  SPDX-License-Identifier: Apache-2.0
--  Unit: Payment_Types (spec)
--  Abstract: Defines the amount and deadline encoded in a payment datum.

with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;

package Payment_Types with SPARK_Mode is
   type Payment_Terms is record
      Amount_Lovelace : Big_Integer;
      Deadline_Ms     : Big_Integer;
   end record;
end Payment_Types;
