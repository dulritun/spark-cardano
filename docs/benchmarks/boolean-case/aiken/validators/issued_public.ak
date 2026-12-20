// SPDX-License-Identifier: Apache-2.0
// File: issued_public.ak
// Abstract: Authorize exactly one named token under the current minting policy.

use aiken/builtin

const issuer = #"11111111111111111111111111111111111111111111111111111111"
const token = #"535043"

fn signed_by(raw: List<Data>) -> Bool {
  when raw is {
    [] -> False
    [key, ..remaining] ->
      if builtin.un_b_data(key) == issuer { True } else { signed_by(remaining) }
  }
}

fn named_quantity(raw: List<Pair<Data, Data>>, name: ByteArray) -> Int {
  when raw is {
    [] -> 0
    [Pair(found, amount), ..remaining] ->
      if builtin.un_b_data(found) == name { builtin.un_i_data(amount) }
      else { named_quantity(remaining, name) }
  }
}

fn own_policy(raw: List<Pair<Data, Data>>, id: ByteArray) -> List<Pair<Data, Data>> {
  when raw is {
    [] -> []
    [Pair(found, assets), ..remaining] ->
      if builtin.un_b_data(found) == id { builtin.un_map_data(assets) }
      else { own_policy(remaining, id) }
  }
}

validator issued_public {
  mint(action: Int, id: ByteArray, tx: Data) {
    let Pair(tag, fields) = builtin.un_constr_data(tx)
    expect tag == 0
    expect [_, _, _, _, minted, _, _, _, signatories, _, _, _, _, _, _, _] = fields
    expect action == 0 || action == 1
    let assets = own_policy(builtin.un_map_data(minted), id)
    expect [Pair(name, _)] = assets
    signed_by(builtin.un_list_data(signatories))
      && builtin.un_b_data(name) == token
      && named_quantity(assets, token) == if action == 0 { 1 } else { -1 }
  }

  else(_) { fail }
}
