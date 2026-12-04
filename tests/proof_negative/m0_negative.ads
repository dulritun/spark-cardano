--  SPDX-License-Identifier: Apache-2.0
--  Unit: M0_Negative (spec)
--  Abstract: Specifies Boolean negation for the negative proof control.

package M0_Negative with SPARK_Mode is
   function Negate (Value : Boolean) return Boolean
     with Post => Negate'Result = not Value;
end M0_Negative;
