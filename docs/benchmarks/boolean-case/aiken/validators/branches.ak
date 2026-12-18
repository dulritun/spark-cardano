// SPDX-License-Identifier: Apache-2.0
// File: branches.ak
// Abstract: Match the checked integer branches of the public SPARK fixture.

const lo = -2_147_483_648
const hi = 2_147_483_647

validator branches {
  spend(datum: Option<Int>, action: Int, _own: Data, _tx: Data) {
    expect Some(value) = datum
    expect value >= lo && value <= hi && action >= lo && action <= hi
    if action == 0 {
      value == 0
    } else {
      let negative_path = value < 0 && value + 1 < 0
      let positive_path = action == 1 || value < hi && value + 1 > 0
      (negative_path || positive_path) && action != 3
    }
  }

  else(_) { fail }
}
