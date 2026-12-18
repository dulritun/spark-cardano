// SPDX-License-Identifier: Apache-2.0
// File: counter_public.ak
// Abstract: Require a unique continuation with the same address and value.

use aiken/builtin

fn unpack(value: Data, tag: Int) -> List<Data> {
  let Pair(actual, fields) = builtin.un_constr_data(value)
  expect actual == tag
  fields
}

fn locked_input(inputs: List<Data>, own: Data, found: Option<Pair<Data, Data>>) -> Pair<Data, Data> {
  when inputs is {
    [] -> {
      expect Some(result) = found
      result
    }
    [input, ..tail] -> {
      expect [reference, resolved] = unpack(input, 0)
      expect [address, value, _, _] = unpack(resolved, 0)
      expect [payment, stake] = unpack(address, 0)
      if reference == own {
        expect None = found
        expect [_] = unpack(payment, 1)
        expect [] = unpack(stake, 1)
        locked_input(tail, own, Some(Pair(address, value)))
      } else {
        expect [_] = unpack(payment, 0)
        locked_input(tail, own, found)
      }
    }
  }
}

fn continuation(outputs: List<Data>, address: Data, value: Data, next: Int, seen: Bool) -> Bool {
  when outputs is {
    [] -> seen
    [output, ..tail] -> {
      expect [destination, amount, datum, _] = unpack(output, 0)
      if destination == address {
        expect !seen && amount == value
        expect [state] = unpack(datum, 2)
        expect builtin.un_i_data(state) == next
        continuation(tail, address, value, next, True)
      } else {
        continuation(tail, address, value, next, seen)
      }
    }
  }
}

validator counter_public {
  spend(datum: Option<Int>, action: Int, own: Data, tx: Data) {
    expect Some(current) = datum
    if current == 3 {
      action == 0
    } else {
      expect current >= 0 && current < 3 && action == current + 1
      expect [inputs, _, outputs, ..] = unpack(tx, 0)
      let Pair(address, value) = locked_input(builtin.un_list_data(inputs), own, None)
      continuation(builtin.un_list_data(outputs), address, value, action, False)
    }
  }
}
