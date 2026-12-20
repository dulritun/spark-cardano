# Conway validator portfolio

The portfolio measures the same transactions against independent SPARK for Cardano and Aiken validators. The release workload includes ticket orders, escrow release and refund, token mint and burn, a stateful counter, reward withdrawals, certificates, voting and proposing. Additional fixtures exercise raw transaction data, cryptography and integer folds. The [case table](outcomes.csv) gives both observed outcomes for every case, the [artifact table](scripts.csv) identifies every script, its size and the SHA-256 fingerprint of the independent Aiken source, and the [escrow sweep](escrow-costs.csv) gives the scaling measurements.

Both implementations matched all 295 expected decisions across 19 validator pairs. Each accepted 92 cases and rejected 203. The 18 escrow scaling transactions were run separately, and each was accepted by both scripts. Aiken emitted the smaller envelope in all 19 pairs and used fewer steps and memory units for all 92 accepted portfolio cases under this cost model.

## Protocol 11 Boolean branch comparison

The [public four-policy comparison](boolean-case/README.md) rebuilds baseline SPARK, optimized SPARK and fresh Aiken references, then evaluates matching escrow, minting, counter and branch-heavy transactions under one protocol 11 offline ledger profile. It also checks that the optimized compiler's protocol 10 output remains byte-identical to baseline. This is separate from the protocol 10 portfolio below.

## Capability matrix

| Capability | SPARK for Cardano example | Aiken reference and coverage |
| --- | --- | --- |
| Checked scalar arithmetic and short-circuiting | Five-ticket pack order using a signed 32-bit Ada integer | Ticket-order reference checks overflow, bad data, mismatched purposes and integer boundaries. |
| Typed data, enumeration and ledger-integer amounts | [Escrow datum and actions](../../examples/escrow/escrow_types.ads) | Escrow reference decodes an equivalent datum and redeemer, including malformed variants. |
| Spending authorization, deadline and payout | [Escrow](../../examples/escrow/escrow.adb) | Native escrow suite checks recipient, multi-asset payout and the boundary between release and refund. |
| Typed parameters, mint and burn | [Issued token](../../examples/minting/issued_token.adb) | Issued-token reference checks the signed issuer, asset name and quantity. |
| Stateful transitions and continuing outputs | [Counter](../../examples/counter/advance_counter.adb) | Counter reference checks an increment, preserved value, datum and unique continuing address. |
| Rewarding, certifying, voting and proposing | [Dedicated and multi-purpose handlers](../../examples/purposes) | Four dedicated scripts plus one dispatching across all six roles. These measurements use synthetic transactions. Signed public proposing remains unverified. [Ledger evidence](../verification.md#m6-proposing-evidence) |
| Raw transaction data, lists, maps and native assets | [Transaction inspection](../../examples/transaction) | Independent full-context and asset-map references select fields and reject malformed input. |
| Byte strings, hashing and detached signatures | [Crypto examples](../../examples/crypto) | Three digest references and one Ed25519 reference exercise matching and mismatching inputs. |
| Collection recursion and a named integer reducer | [Collection examples](../../examples/collections) | Paired list sum and left-fold references cover large values, empty input, bad elements and fold order. The measured Ada reducer has two ledger-integer arguments and returns a ledger integer. |
| Bounded iteration and reusable packages | [Generic weighted range](../../examples/collections/weighted_ranges.ads) and [instance](../../examples/collections/range_rules.ads) | The score reference processes inclusive ranges with an arbitrary-precision index, checks empty ranges and rejects 65 items under the example's explicit 64-item budget policy. The compiler supports a direct generic package instance with positional literal ledger-integer actuals. |
| Nested patterns and state transitions | [Nested case statement](../../examples/transitions/claim_change.adb) | The transition reference checks both variant tags, active quantities, empty alternatives, malformed constructors and claims. Access to a quantity occurs only in its active variant. |
| Name resolution across units | [Six-program frontend study](../multi-unit-frontend.md) | GNAT checked legality. Libadalang resolved the selected declaration in all five legal programs. The current frontend compiled three, and reported its restrictions for the overload and two-package cases. Both rejected the unknown name. |
| Interchange and author tooling | [Blueprint, testing and benchmarking commands](../../README.md) | The developer-workflow suite exercises independent Aiken blueprint consumption, test replay and parameter application. These separately verified tools contribute no policy rows to the cost table. |
| Source and compiled-script properties | [Escrow proof coverage](../escrow-assurance.md) | Named authorization and settlement properties are checked for the compiled SPARK escrow under the documented assumptions. The paired execution rows measure decisions and costs. |

The Ada alternative to an Aiken higher-order traversal is a statically selected expression function passed to a typed fold. The range example adds an author-chosen work limit, so its parity applies to that bounded policy. Records and ordered map entries cover named products and key/value pairs in this portfolio. General tuples, text processing, generic type or subprogram formals, unrestricted function values and arbitrary author recursion have no paired evidence here. The compiler can report Ada legality and unsupported subset constructs with source locations. The [frontend decision](../multi-unit-frontend.md) identifies the remaining restrictions on overload and import resolution.

## Measurement rules

The compiler source was archived from commit `04a38e440eee8a3d489a53fd71e1ba93144a7040`. The pinned tools are Aiken `v1.1.24+bacbeb3`, GNAT 16.1.0, UPLC 1.73.0.0 at `889179340895f53f3fbf00502d220fedfbb5b737` and cardano-cli 11.7.0.0. The ledger is Conway protocol 10.0, with the protocol parameter and era-history SHA-256 values enforced by the [offline evaluator](../../tests/m2/oracle/evaluate.py). The minting and purpose suites apply the synthetic issuer parameter `33` repeated 28 times.

Script bytes count decoded `cborHex` bytes in the Plutus V3 text envelope. Each accepted case records total steps and memory across its script witnesses. Both totals must fit the pinned per-transaction ceilings of 10,000,000,000 steps and 14,000,000 memory units. A rejected case must produce the expected ledger script failure. Its cost columns are empty because the CLI returns no execution units for that rejection. The timings, fees, signed transaction sizes and propagation of a live deployment fall outside these measurements.

The escrow sweep varies one dimension at a time, then varies all four together. The counts in the CSV omit the one escrow input, the one full-value seller payout and the collateral input from the funding/change dimensions. Each native asset comes from a distinct policy. The required buyer sorts last in the signer set, the escrow reference sorts last among regular inputs, and the exact payout is the last output. This exercises full searches on accepted paths.

| Escrow release workload | SPARK steps | Aiken steps | SPARK memory | Aiken memory |
| --- | ---: | ---: | ---: | ---: |
| One funding input, one change output, no tokens, one signer | 83,552,901 | 64,338,212 | 280,712 | 172,227 |
| Sixteen funding inputs, other dimensions at baseline | 296,608,881 | 244,121,987 | 984,017 | 671,832 |
| Sixteen funding inputs, change outputs, asset policies and signers each | 405,316,539 | 356,485,940 | 1,276,007 | 878,997 |

For the generic range scorer at its 64-item boundary, the 525-byte SPARK script uses 82,619,361 steps and 317,181 memory units. The 217-byte Aiken script uses 64,221,338 steps and 219,069 memory units. Both reject length 65 under the example policy. The nested-state validator occupies 559 bytes in SPARK and 322 bytes in Aiken. The case table identifies the tested list lengths and iteration counts.

The SPARK escrow contains 2,146 bytes and the Aiken escrow contains 995. Input growth costs the most of the four individual sweeps. Raising funding inputs from one to sixteen adds 213,055,980 SPARK steps and 703,305 memory units. The tables above describe the M9 release.

## Optimized escrow input scan

The compiler now shares list and constructor operations across ordinary inputs. The compiled escrow is 2,004 bytes, down from 2,146. All 18 accepted workloads use fewer steps and memory units than the M9 escrow. The independent Aiken reference reproduced its M9 costs in every row. [Input decoder](../../compiler/ada/compiler-ledger_context.adb) · [Script identities and costs for all 18 workloads](escrow-input-scan.json)

| Escrow release workload | Optimized steps | Steps saved vs. M9 | Optimized memory | Memory saved vs. M9 |
| --- | ---: | ---: | ---: | ---: |
| One funding input at baseline | 81,536,901 | 2,016,000 (2.4%) | 268,112 | 12,600 (4.5%) |
| Sixteen funding inputs, other dimensions at baseline | 278,272,881 | 18,336,000 (6.2%) | 869,417 | 114,600 (11.6%) |
| Sixteen funding inputs, change outputs, asset policies and signers each | 386,980,539 | 18,336,000 (4.5%) | 1,161,407 | 114,600 (9.0%) |

Increasing only the number of funding inputs from one to sixteen now adds 196,735,980 steps and 601,305 memory units. The comparison uses the same release transactions, ledger parameters and input ordering as the original sweep. [Escrow assurance checks](../escrow-assurance.md)

## Verify the public evidence

The [release manifest](evidence.json) records the tested compiler commit, tool versions, ledger profile, all 19 script pairs, the original private suite and scaling receipt SHA-256 values, and the SHA-256 of each public table. The original independent source and transaction fixtures are retained privately. Any reader can validate the published tables and replay the paired escrow sweep using the [frozen Aiken escrow](../../tests/m9/fixtures/aiken-escrow.plutus). A maintainer with the original receipts can also pass their directory using `--receipts`.

```sh
python3 tests/m9/verify_portfolio.py
python3 tests/m9/evidence_controls.py
```

## Reproduce the escrow measurements

Use the [pinned compiler and offline Cardano tools](../../README.md). From the repository root with the executables on `PATH`, run the following commands.

```sh
alr -n exec -- spc build examples/escrow/escrow.gpr --entry Escrow \
    --target plutus-v3-spending -o /tmp/spc-escrow.plutus
alr -n exec -- python3 tests/m9/escrow_costs.py /tmp/spc-escrow.plutus --check-input-scan
```

The command evaluates both scripts by default. An optional second positional argument selects another Aiken envelope. The frozen Aiken escrow has Cardano script hash `c0c1c1cd44d6106347a5078c0826c131e136c354f302631c31527c6d`. The tool builds matched unsigned transactions and prints JSON with the script hashes, sizes and measured execution units. The project keeps the full independent Aiken reference sources, paired suite runners and detailed transaction fixtures in its private comparison workspace.

To replay the historical M9 sweep, build the SPARK escrow from revision `04a38e440eee8a3d489a53fd71e1ba93144a7040`, then pass that envelope to the same measurement command with `--check-baseline`. The two flags each check the script identities and exact execution units for their corresponding release.
