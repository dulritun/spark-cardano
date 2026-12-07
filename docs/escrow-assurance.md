# Escrow assurance

GNATprove checks the native Ada escrow against its Release and Refund contracts. Independent symbolic checks on the serialized Plutus V3 script establish that success requires buyer authorization, a full-value payout to the correct enterprise address, a validity interval on the correct side of the deadline, and no other ordinary script input. The receipt binds these results to the script hash. [Ada policy](../examples/escrow/escrow.adb) · [Source contract](../tests/m10/escrow.ads) · [Target authorization check](../tests/m10/target_check.py) · [Target settlement check](../tests/m10/settlement_check.py)

## Reproduce a receipt

Use the pinned toolchain and the CLI setup from the repository README. Run the following command from a clean checkout. It compiles the escrow in a temporary source snapshot, checks its identity against Cardano CLI, and writes JSON to standard output. Supply the script hash obtained from the deployment you want to verify. [Toolchain setup](../README.md#toolchain-setup) · [Proof command](../scripts/prove-escrow)

```sh
alr -n exec -- sh -c 'scripts/prove-escrow --negative-controls \
  --expect-script-hash 7d432f68b3588e65275ebcd5f0ffab7e0fa081b826045f9301937ddf \
  > escrow-assurance.json'
```

The receipt lists the SHA-256 digests of the selected source, compiler, checker and toolchain setup files. `sourceRevision` identifies the Git commit whose tree matches those listed paths, including executable modes and the CLI symlink. A change to a listed input leaves this field null. Other paths fall outside this comparison.

The receipt also records GNATprove options, tool-reported versions and SHA-256 digests of the named executable files and bundled cvc5. Version strings are self-reported. The digests identify particular binaries for comparison with trusted copies. Binary hashes can differ across platforms. The receipt's scope excludes dynamically loaded libraries, transitive toolchain dependencies and the host operating system.

The Cardano script hash is BLAKE2b-224 of the V3 language byte `03` followed by the ledger-serialized script bytes. The escrow built with the optimized input decoder has the script hash in the command above, 2,004 serialized bytes, and envelope SHA-256 `c4d5930e41318cc2488ab7835868d5421f2eaccf31734fe5e1a8ec014db0b980`.

The original M5 escrow has script hash `f49291467f5b7c79cb5816fd08a70069335cbfc07ea770449fcc9570`, 2,146 serialized bytes, and envelope SHA-256 `888e6cd9508b4cf66a2387548772226d49386f83aa93ba712717fe85e27f3a23`. To reproduce its assurance receipt, use commit `21228cd88aceb9537d1f9e7ad48848af0cadde31` with that script hash. [Original escrow assurance](https://github.com/dulritun/spark-cardano/blob/21228cd88aceb9537d1f9e7ad48848af0cadde31/docs/escrow-assurance.md)

## Claims and assumptions

| Evidence | Scope |
| --- | --- |
| Ada Release contract | For every well-typed datum and spending context, the result equals the conjunction of distinct parties, a positive deadline, buyer authorization, a validity interval before the deadline, and full payout to the seller. |
| Ada Refund contract | The same equivalence holds with a validity interval starting at or after the deadline and full payout to the buyer. |
| UPLC buyer authorization | For Release and Refund, every execution in the target domain rejects if the required signers omit the buyer. This includes an empty list, arbitrarily many other signers, equal or different parties, and every integer deadline. |
| UPLC full payout | At least one output pays the entire canonical Value of the script's own ordinary input to the seller on Release or the buyer on Refund, at that party's enterprise key address. This includes all lovelace and every policy, token name and quantity. |
| UPLC input isolation | Both actions reject a transaction that also consumes a different script input. Two escrows cannot claim the same payout. |
| UPLC interval | Release requires a finite upper endpoint before the deadline, or equal to it and open. Refund requires a finite lower endpoint at or after the deadline, including equality with either closure. |
| UPLC datum guards | Both actions require distinct buyer and seller hashes and a positive deadline. |
| Concrete UPLC execution | The pinned upstream evaluator accepts one valid Release and one valid Refund on the very same serialized artifact. These examples exercise successful paths. |

GNATprove reads the actual `examples/escrow/escrow.adb` and a proof-only declaration from a separate project. The solver treats the four `Cardano.Contexts` queries as pure functions of their arguments. Interpreting the source result as ledger authorization, time validity and full payout assumes these queries faithfully implement their documented ledger meanings. The ledger checks key witnesses corresponding to required signers. [Query interface](../library/cardano-contexts.ads) · [Ledger and wire verification](verification.md#m5-native-ada-escrow)

### Target domain

The checker reads the actual serialized script through the pinned upstream Flat decoder. Its domain is the canonical Conway V3 spending context with a present escrow datum, either declared action, 28-byte buyer and seller keys, any integer deadline, and finite lists of signers, ordinary inputs and outputs of arbitrary lengths. The ledger resolves input references and checks the witnesses for required signers. Other fields can take any ledger-valid values. The target proof trusts the upstream decoder, the symbolic interpreter, the modeled builtin semantics and this wire layout. Separate wire regressions cover malformed synthetic contexts. [Plutus V3 transaction and context definitions](https://plutus.cardano.intersectmbo.org/haddock/latest/plutus-ledger-api/PlutusLedgerApi-V3-Contexts.html) · [Ledger and wire verification](verification.md#m5-native-ada-escrow)

### How the target checks establish each implication

- **Authorization.** The checker runs the program with a symbolic signer list that omits the buyer. Every execution rejects, including the empty list and lists with arbitrarily many other keys.
- **Payout.** Select an arbitrary canonical multiasset Value for the resolved own input. Every ordinary input with the spending purpose's reference carries this Value. Other inputs can carry arbitrary Values. Each output has an address different from the required enterprise address, or its entire Value differs from the selected Value. These alternatives cover every output that fails the payout. Both actions reject for any list of such outputs, with arbitrary required signers and validity intervals. The checker models the ledger's canonical Values as opaque maps and uses equality on complete Plutus Data values. This includes arbitrary numbers of policies and assets.
- **Input isolation.** Select a different ordinary input with a script payment credential. At each step it is the current head or lies in the remaining list. Other inputs can carry key or script credentials. Both actions reject for every placement of that additional script input.
- **Time.** Each endpoint can be infinite or a finite integer. For finite endpoints the model distinguishes times before, equal to and after the deadline, with open and closed bounds. The release proof explores every forbidden upper bound, and the refund proof explores every forbidden lower bound. The other bound is unrestricted. On the time proof, the input and output lists are unrestricted. A program that reaches settlement after a forbidden bound can therefore expose a returning path.
- **List induction.** For a walker over a finite list, the checker interprets the decoded lambda on the empty list and on an arbitrary head with a strict tail. Only a recursive call on that strict tail, to the same function body with the same parameter, captured environment and list invariant, may use its induction hypothesis. A nested helper over the remaining inputs establishes its own result range. Undecided comparisons and Boolean summaries explore both truth values.

A potentially successful execution in any forbidden domain, an unsupported operation or an exhausted checker bound causes verification to fail. The receipt reports symbolic paths for each obligation. The list lengths covered by induction are unbounded. The concrete upstream evaluator also exercises valid releases and refunds. Ledger budget exhaustion can only remove successful executions.

## Negative controls

`--negative-controls` uses a temporary source snapshot. Removing the Ada buyer guard must fail GNATprove. Redirecting the compiled signer-field projection must invalidate the authorization check. The settlement controls build variants with a wrong recipient, omitted value comparison, a payout sized to the first input, incorrect release and refund deadline comparisons, or permission for another script input. Each settlement variant must expose the expected returning path or true rejection-only walker result for its named action and property. An unsupported operation, missing induction or checker limit fails the verification command. The receipt identifies each symbolic result and hashes its concrete witness context. For each settlement control the official UPLC evaluator must also reject the specified bad transaction on the original and accept it on the weakened program.

These proofs cover the named escrow safety properties. The ledger cost and network suites provide the evidence for concrete transactions within their protocol budgets.
