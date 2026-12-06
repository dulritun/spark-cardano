--  SPDX-License-Identifier: Apache-2.0
--  Unit: Choice (spec)
--  Abstract: Defines two expression functions distinguished by operand type.

package Choice with SPARK_Mode is
   function Adjust (X : Boolean) return Boolean is (not X);
   function Adjust (X : Integer) return Integer is (X + 1);
end Choice;
