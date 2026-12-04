--  SPDX-License-Identifier: Apache-2.0
--  Unit: Increment (spec)
--  Abstract: Specifies the input bound and result for the increment proof.

function Increment (Value : Integer) return Integer
  with SPARK_Mode,
       Pre  => Value < Integer'Last,
       Post => Increment'Result = Value + 1;
