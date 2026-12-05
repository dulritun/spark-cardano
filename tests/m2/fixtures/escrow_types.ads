--  SPDX-License-Identifier: Apache-2.0
--  Unit: Escrow_Types (spec)
--  Abstract: Defines the two redeemer actions in their on-chain ordinal order.

package Escrow_Types with SPARK_Mode is
   type Escrow_Action is (Release, Refund);
end Escrow_Types;
