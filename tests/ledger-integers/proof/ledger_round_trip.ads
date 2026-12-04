--  SPDX-License-Identifier: Apache-2.0
--  Unit: Ledger_Round_Trip (spec)
--  Abstract: Specifies that widening and narrowing preserve every native Integer.

function Ledger_Round_Trip (Value : Integer) return Integer
  with SPARK_Mode,
       Post => Ledger_Round_Trip'Result = Value;
