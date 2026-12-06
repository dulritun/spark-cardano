--  SPDX-License-Identifier: Apache-2.0
--  Unit: Transition_Terms (spec)
--  Abstract: Define a contract state with an optional pending quantity.

with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;

package Transition_Terms with SPARK_Mode is
   type Pending (Present : Boolean := False) is record
      case Present is
         when False => null;
         when True => Quantity : Big_Integer;
      end case;
   end record;

   type State (Active : Boolean := False) is record
      case Active is
         when False => null;
         when True => Change : Pending;
      end case;
   end record;
end Transition_Terms;
