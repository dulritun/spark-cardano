--  SPDX-License-Identifier: Apache-2.0
--  Unit: M0_Increment (spec)
--  Abstract: Specifies the safe input range and result of integer increment.

package M0_Increment with SPARK_Mode is
   function Increment (Value : Integer) return Integer
     with Pre  => Value < Integer'Last,
          Post => Increment'Result = Value + 1;
end M0_Increment;
