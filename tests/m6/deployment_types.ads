--  SPDX-License-Identifier: Apache-2.0
--  Unit: Deployment_Types (spec)
--  Abstract: Define a range of permitted action codes for deployment tests.

package Deployment_Types with SPARK_Mode is
   type Limits is record
      Minimum : Integer;
      Maximum : Integer;
   end record;
end Deployment_Types;
