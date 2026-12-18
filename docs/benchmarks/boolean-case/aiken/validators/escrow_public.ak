// SPDX-License-Identifier: Apache-2.0
// File: escrow_public.ak
// Abstract: Match the public SPARK escrow's buyer, deadline and full-payout rule.

use aiken/builtin

fn constructor(raw: Data, number: Int) -> List<Data> {
  let Pair(tag, contents) = builtin.un_constr_data(raw)
  expect tag == number
  contents
}

fn member(values: List<Data>, wanted: Data) -> Bool {
  when values is {
    [] -> False
    [first, ..others] -> first == wanted || member(others, wanted)
  }
}

fn recipient_address(key: Data) -> Data {
  builtin.constr_data(0, [builtin.constr_data(0, [key]), builtin.constr_data(1, [])])
}

fn own_value(inputs: List<Data>, own: Data, previous: Option<Data>) -> Data {
  when inputs is {
    [] -> {
      expect Some(value) = previous
      value
    }
    [input, ..others] -> {
      expect [reference, resolved] = constructor(input, 0)
      expect [address, value, _, _] = constructor(resolved, 0)
      expect [payment, _] = constructor(address, 0)
      if reference == own {
        expect None = previous
        expect [hash] = constructor(payment, 1)
        expect builtin.length_of_bytearray(builtin.un_b_data(hash)) == 28
        own_value(others, own, Some(value))
      } else {
        expect [hash] = constructor(payment, 0)
        expect builtin.length_of_bytearray(builtin.un_b_data(hash)) == 28
        own_value(others, own, previous)
      }
    }
  }
}

fn receives(outputs: List<Data>, recipient: Data, value: Data) -> Bool {
  when outputs is {
    [] -> False
    [output, ..others] -> {
      expect [address, amount, _, _] = constructor(output, 0)
      if address == recipient && amount == value { True }
      else { receives(others, recipient, value) }
    }
  }
}

fn time_matches(bound: Data, cutoff: Int, releasing: Bool) -> Bool {
  expect [endpoint, closure] = constructor(bound, 0)
  let closed = closure == builtin.constr_data(1, [])
  expect closed || closure == builtin.constr_data(0, [])
  let Pair(kind, fields) = builtin.un_constr_data(endpoint)
  if kind == 1 {
    expect [instant] = fields
    let time = builtin.un_i_data(instant)
    if releasing { time < cutoff || time == cutoff && !closed }
    else { time >= cutoff }
  } else {
    expect kind == 0 || kind == 2
    expect [] = fields
    False
  }
}

validator escrow_public {
  spend(datum: Option<Data>, action: Int, own: Data, tx: Data) {
    expect Some(raw) = datum
    expect [buyer, seller, raw_deadline] = constructor(raw, 0)
    expect builtin.length_of_bytearray(builtin.un_b_data(buyer)) == 28
    expect builtin.length_of_bytearray(builtin.un_b_data(seller)) == 28
    let deadline = builtin.un_i_data(raw_deadline)
    expect buyer != seller && deadline > 0 && (action == 0 || action == 1)
    expect [inputs, _, outputs, _, _, _, _, interval, signers, _, _, _, _, _, _, _] = constructor(tx, 0)
    expect [lower, upper] = constructor(interval, 0)
    let releasing = action == 0
    let recipient = if releasing { seller } else { buyer }
    member(builtin.un_list_data(signers), buyer)
      && time_matches(if releasing { upper } else { lower }, deadline, releasing)
      && receives(
        builtin.un_list_data(outputs),
        recipient_address(recipient),
        own_value(builtin.un_list_data(inputs), own, None),
      )
  }

  else(_) { fail }
}
