--  SPDX-License-Identifier: Apache-2.0
--  Unit: Other (spec)
--  Abstract: Provides a separate package with the same integer function name.

package Other with SPARK_Mode is
   function Adjust (X : Integer) return Integer is (X - 1);
end Other;
