# Compiler verification record

M0 establishes build, test, and proof checks. It does not implement Ada-to-UPLC translation or verify a compiler or ledger script.

## M0 results

| Check | Status | Evidence |
| --- | --- | --- |
| Checkout audit | Pass | `git rev-parse --show-toplevel`, `git remote get-url origin`, and `git status --short --branch` confirmed the `dulritun/spark-cardano` checkout and its clean documentation baseline at `3315551`. `git check-ignore alire/alire.lock` confirmed the generated lockfile is ignored. No implementation or verification plan was present at the baseline. |
| Native build and smoke test | Pass on Apple Silicon macOS 27.0 | Used a fresh source-only copy of the baseline plus the M0 files and an isolated tool installation. `sh scripts/m0-setup` and `alr -n exec -- sh scripts/m0-check all` completed. Increment returned 7 for 6 and `Integer'Last` for `Integer'Last - 1`. Both `Integer` and its base type ranged from −2147483648 to 2147483647. `(Integer'Last + 1) + (-1)` raised `Constraint_Error` despite its mathematical result being representable. |
| Proof controls | Pass on Apple Silicon macOS 27.0 | GNATprove discharged four checks, including the `Increment` postcondition and both overflow checks. The separate valid SPARK `Negate` fixture reported `postcondition might fail` at `m0_negative.ads:3:19` and exited 1. The wrapper succeeded only after recognizing the expected diagnostic and exit status. |
| Linux CI | Pass on Ubuntu 24.04 | The hosted runner installed the pinned toolchain and passed the build, smoke test and proof controls for M0 commit `f8af08d`. [Branch run](https://github.com/dulritun/spark-cardano/actions/runs/46896832863), [PR run](https://github.com/dulritun/spark-cardano/actions/runs/46897227144). |
| External UPLC probe | Pass on Apple Silicon macOS 27.0 | The published executable from Plutus `1.73.0.0` (revision `889179340895f53f3fbf00502d220fedfbb5b737`) returned `(con integer 7)` for the probe below. |
| External frontend and dependency decisions | Open | No external frontend was selected or linked at M0. Review the exact version, license terms, and dependency tree before adopting one. |

## Reproduce the native checks

Run the isolated setup in the [README](../README.md) from a checkout without build outputs. The tested tools were Alire `2.1.1`, `gnat_native=16.1.0`, `gprbuild=26.0.1` (binary reports `26.0.0`), and GNATprove FSF `16.1.0` with its bundled cvc5 `1.3.2`. The setup script pins the Alire index at `1e7ca95ddc292ef3b496c35b6e4df7a96d8c5fe9`. The GPR projects use Ada 2022, enabled assertions, and strict overflow checks for code and assertions (`-gnat2022 -gnata -gnato11`).

The proof commands are in `scripts/m0-check`. The proof scope is the `M0_Increment` unit under its stated precondition. Neither that proof nor the native execution test covers a future translator.

## M0 frontend and target investigation

Evaluate Libadalang behind a project-owned adapter. Its syntax tree and name/type queries can feed the adapter, but GNAT should check Ada legality and the project must check subset membership separately. Before adoption, test three small fixtures covering legal supported Ada, illegal Ada, and legal but unsupported Ada. [Libadalang user manual](https://docs.adacore.com/live/wave/libadalang/html/libadalang_ug/introduction.html)

Keep the [Plutus release](https://github.com/IntersectMBO/plutus/releases/tag/1.73.0.0) CLI outside the project as an independent reference process. For the observed run, the SHA-256 of `uplc-aarch64-darwin-ghc96` matched `33315d00f80f8e2e4071ea26dfe7b54a93cbd4ff1a7d055028dd42f44347efd0`. With that executable on `PATH` as `uplc`, run:

```sh
printf '%s\n' '(program 1.0.0 [(lam x x) (con integer 7)])' |
  uplc evaluate --input-format textual --builtin-semantics-variant G
```

This is a textual UPLC `1.0.0` probe with no builtins. It does not select the M1 builtin allowlist or a ledger language or cost profile.

Alire and GPRbuild are external build tools. GNAT compiles the native fixture, which uses the GNAT Ada runtime for normal execution. GNATprove and cvc5 are external proof tools. The Plutus evaluator is an external test oracle. No third-party tools, source, or fixtures are bundled. Review the GNAT runtime and any selected frontend or copied artifact before distribution. The project has adopted Apache 2.0 with additional permission for project-owned code embedded in generated validators. [Project license and generated-validator permission](../README.md#license)

## M1 prototype baseline

The initial M1 prototype used a project-owned Python standard-library parser for the documented subset. The driver checked the standalone source with GNAT. The parser resolved names and constructed typed, scoped expressions. The emitter erased types, emitted checks for dynamic arithmetic and delayed conditional alternatives. The supported source and target profiles are in the [README](../README.md#m1-source-and-target-profiles).

Run the Python prototype checks with `alr -n exec -- scripts/m1-check --backend python` and the external Plutus evaluator on `PATH`. Both backends share this test procedure. The test builds the Ada fixtures with enabled assertions and strict overflow checks. It compiles the same bodies to UPLC, applies all arguments and compares the native and CEK outcomes against the expected result. An expected target overflow requires the compiler’s trace marker and the evaluator’s explicit error. The tests also exercise rejected input and output preservation.

The proof run uses the actual `Increment` body with a [proof-only specification](../tests/m1/proof/increment.ads). Under `Value < Integer'Last`, the named postcondition requires `Increment'Result = Value + 1`. The executable differential fixture has no precondition, so testing `Integer'Last` reaches the arithmetic operation. The proof covers this source body and specification. Agreement on the tested native and CEK inputs provides separate evidence about translation. General translation correctness and ledger behavior remain open.

| M1 check | Observed result |
| --- | --- |
| Native and CEK execution | Passed on Apple Silicon macOS with Python 3.9.6, GNAT 16.1.0 and Plutus 1.73.0.0. All 46 cases across eight functions matched, including six mapping to seven, both signed bounds, intermediate overflow, eager initialization, comparisons and short-circuit evaluation. |
| Determinism and rejection | Compiling each fixture twice produced identical bytes. GNAT rejected an undefined name. The subset checker rejected multiplication and an out-of-range static intermediate. All three failures preserved the previous artifact. |
| Source proof | GNATprove 16.1.0 with cvc5 discharged four obligations for `Increment` under its proof precondition, including termination, the postcondition, and overflow checks in the body and contract. |
| Hosted Linux CI | Passed on Ubuntu 24.04 for M1 commit `e1661e1`. The M0 proof controls and the M1 differential and proof checks passed on both the [branch run](https://github.com/dulritun/spark-cardano/actions/runs/47001453970) and the [PR run](https://github.com/dulritun/spark-cardano/actions/runs/47001479515). |

## First Ada/SPARK addition compiler

At commit `898c157`, `alr -n exec -- scripts/m1-check --backend ada` tested the first Ada executable and proved its parser and lowering packages. The four fixtures add 0, 1, 12 and 2,147,483,647. They check results at the last safe input and tagged overflow where a larger input exists.

The specialized emitter calculates `Integer'Last - Addend` and places that literal in the UPLC comparison. For every signed 32-bit input and nonnegative source addend, the [SPARK lowering contract](../compiler/ada/addition_lowering.adb) establishes that passing the comparison is equivalent to the mathematical sum fitting in the source range. The full M1 emitter retains this specialization.

On Apple Silicon macOS the Ada backend passed all 15 differential cases, emitted identical bytes on repeated compilation and preserved the previous artifact for all three rejected inputs. GNATprove 16.1.0 discharged all 116 checks in the two compiler packages and all four checks for the separate increment source proof. The default Python backend passed its 46 cases in the same environment.

## Full M1 Ada compiler

The default compiler constructs typed expressions and bindings from GNAT-checked source. Its validator checks each operand's type and position, the result type of the function, and which bindings each local initializer can see. The emitter uses strict UPLC application for local initializers and delays alternatives for conditionals and short-circuit operators.

| Check | Local evidence on Apple Silicon macOS |
| --- | --- |
| Ada execution | `alr -n exec -- scripts/m1-check` passed 67 native-versus-CEK cases across 14 functions, including integer extrema, overflowing intermediates, strict Boolean equality, eager locals and untaken branches. Default and explicit Ada compilation produced identical bytes for each fixture. |
| Python reference | `alr -n exec -- scripts/m1-check --backend python` passed the same 67 cases. Both backends preserved the previous output for all five rejected sources. |
| Intermediate code validation | The Ada check accepted valid intermediate code and rejected nine malformed examples, including missing bindings, self-referential initializers, cyclic and forward expression edges, and a type mismatch. |
| Compiler and source proofs | GNATprove 16.1.0 with cvc5 discharged 102 checks for the lexer, literal folding, IR validator and specialized addition lowering. It separately discharged the four source obligations for the increment fixture. |

The proof gate checks named contracts for token positions, signed decimal conversion, static arithmetic representability, the validated root type, and the specialized addition threshold. The recursive Ada parser, dynamic containers, general UPLC text emitter, and file I/O are outside those proofs. The native and CEK comparisons exercise the complete compilation path for the listed cases.

### Checked integer multiplication

On Apple Silicon macOS, both the default Ada compiler and the Python comparison backend passed all 91 native-versus-CEK cases, including 24 for multiplication. The new cases cover signed endpoints, zero, operator precedence, left-to-right overflow in a chain and an overflowing product in an untaken branch. All seven rejected inputs preserved the output file. They include a static product that overflows before multiplication by zero.

GNATprove discharged all 102 checks on the selected compiler units, including the static arithmetic folding contract extended to multiplication. It also discharged the four obligations on the separate `Increment` fixture. The product execution tests compare the generated UPLC with native GNAT.

The offline Conway evaluator also ran the compiled `Within_Budget` spending validator. It accepted 4 × 25 at the limit of 100 and rejected both 4 × 26 and the overflowing 65,536 × 65,536. [Ada predicate](../tests/m2/fixtures/within_budget.adb)

## Project command

Run `alr -n exec -- scripts/project-check` with the pinned Plutus evaluator on `PATH`. On Apple Silicon macOS, both `spc` and `spark-cardano` compiled project entries from a separate working directory. Project and single-file builds of `Increment` emitted identical UPLC. The CEK evaluator returned 7 for input 6 and reported the tagged overflow at `Integer'Last`.

The integration check selected a second entry, honored the source-file filter and resolved an imported body with a custom filename. A missing entry, invalid project, separate specification, or output path pointing to a project input produced a diagnostic and preserved the existing file.

For `a63baea`, both hosted Ubuntu 24.04 workflows passed the M0, M1 and project checks. [Branch run](https://github.com/dulritun/spark-cardano/actions/runs/47005059114) · [PR #4 run](https://github.com/dulritun/spark-cardano/actions/runs/47005121007)

## M2 Plutus V3 spending validator

Use the pinned compiler and Plutus tools from the README. `alr -n exec -- scripts/m2-check` builds `Datum_Matches` twice, checks byte-for-byte envelope determinism and runs the validator through Cardano CLI 11.7.0.0. The offline cost command builds a Plutus V3 context from a synthetic transaction and its input UTxO. The test pins the upstream Conway preview fixture at protocol 10.0 with 297 V3 cost parameters. The baseline transaction limit is 10,000,000,000 steps and 14,000,000 memory units. The setup script verifies the release binary archive, protocol parameters and era history against their SHA-256 digests. [Protocol fixture](https://github.com/IntersectMBO/cardano-cli/blob/24c05829e854f9b2f56dcb9422bff5ff3ff60f77/cardano-cli/test/cardano-cli-test/files/input/calculate-min-fee/offline-protocol-params-preview.json)

| Check | Local result on Apple Silicon macOS |
| --- | --- |
| Execution | Matching datum and redeemer values of 7 succeeded using 7,522,109 steps and 27,687 memory units. Matching values at both signed 32-bit endpoints also succeeded. |
| Rejections | The ledger evaluator rejected a mismatch, out-of-range values, non-integer data, an absent datum, and invocation under the minting purpose. A control script returning Boolean triggered the ledger’s V3 unit-result diagnostic. The matching script succeeded at its measured budget and exhausted the budget when either limit was reduced by one. |
| Translation and packaging | An asymmetric Ada predicate verified datum/redeemer argument order. An incompatible source signature preserved the previous envelope. The serialized bytes round-tripped through the pinned Plutus CLI, and the independent script hash matched the Cardano CLI. |
| Context decoding | The CEK evaluator ran nine direct context cases, including malformed tags and missing or extra constructor fields. |

These offline runs exercise script evaluation for synthetic, unsigned transactions. The M1 proof results above cover their named units and properties. The M2 adapter and serialization path have execution evidence.

## Signed transactions on a private Conway network

On Apple Silicon macOS, `alr -n exec -- scripts/m2-testnet-check` compiled `Datum_Matches`, launched a fresh Cardano node 11.2.1 with Cardano CLI 11.7.0.0, and confirmed a signed lock of 10 test ada with inline datum `7`. The spending transactions used the same script input, collateral, fee, output and execution budget. Each was signed and declared the script valid so the node actually evaluated the submitted spend.

| Submitted spend | Observed ledger result |
| --- | --- |
| Redeemer `6` | Submission failed with `ValidationTagMismatch` and `FailedUnexpectedly`. Querying the node showed the original script output and 5 test ada collateral were both intact. |
| Redeemer `7` | The node accepted the spend. The confirmed transaction returned 9 test ada to the wallet after a 1 test ada fee. The original script output was consumed and the collateral remained available. |

The launcher creates fresh genesis keys and transaction IDs on every run. The recorded evidence comes from a private network. [Reproduction instructions](../README.md#run-a-signed-lock-and-spend-on-a-local-cardano-network)

## Arbitrary-precision ledger integers

`alr -n exec -- scripts/ledger-integer-check` compared 43 cases across eight Ada functions using native GNAT and the UPLC CEK evaluator. Cases cover 3,000,000,000 lovelace, a deadline of 1,800,000,000,000 milliseconds, operands wider than 64 bits, signed division and remainder, evaluated and skipped zero divisors, and narrowing at and beyond the signed 32-bit limits. The native harness builds GNAT's installed big-integer runtime with its range precondition enabled. The UPLC lowering emits an explicit narrowing check. [Differential suite](../scripts/ledger-integer-check)

GNATprove discharged the source-level postcondition `To_Integer (To_Big_Integer (X)) = X` for every input of type `Integer`. The compiler proof run discharged 111 checks, including the postcondition for validating decimal literals in the intermediate representation. Arithmetic lowering and decoding have differential and ledger execution evidence. [Round-trip specification](../tests/ledger-integers/proof/ledger_round_trip.ads) · [Compiler proof checks](../scripts/m1-check)

`alr -n exec -- scripts/m2-check` exercises V3 spending arguments with independent widths for the datum and redeemer. Equal values at ±2¹⁰⁰ succeed with two ledger-integer parameters. A parameter declared as `Integer` rejects an out-of-range value even when the predicate ignores that parameter. [Offline ledger cases](../scripts/m2-check)

`alr -n exec -- scripts/m2-testnet-check` also locks 10 test ada with inline datum `1800000000000`. The local node rejected redeemer `1799999999999` and preserved the locked output and collateral. It confirmed the matching spend, consumed the locked output and paid 9 test ada to the temporary wallet. [Signed transaction driver](../tests/m2/testnet/spend.py)

## Integer-field record datums

`alr -n exec -- python3 tests/m2/payment_record_check.py` compares seven native GNAT decisions with the raw UPLC function applied to one Plutus Data record and one integer. The serialized spending validator runs through 17 offline Conway cases. These cover the amount and deadline boundaries, swapped positions, wide integers, malformed tags, field counts and types, an absent datum, and a malformed redeemer. Direct-source and project builds must emit identical envelopes. [Cases](../tests/m2/payment_cases.py) · [Differential runner](../tests/m2/payment_record_check.py)

The compiler proof run discharged 113 checks, including the intermediate representation invariant that each record field occupies a leading integer binding. The offline ledger suite checks both bounds of an unused `Integer` field while its `Big_Integer` peer exceeds 64 bits. The local signed-spend check uses the same generated decoder with an inline amount of `3000000000` and deadline of `1800000000000`. [IR validation contract](../compiler/ada/compiler-ir-validation.ads) · [Offline ledger checks](../scripts/m2-check) · [Local signed spends](../scripts/m2-testnet-check)

## Typed redeemers and case expressions

`alr -n exec -- python3 tests/m2/action_check.py` compares six action/datum combinations in native Ada, raw UPLC and the serialized Conway validator. It also exercises a three-action enumeration with a record datum, grouped choices and a final `others`. A selected arm that overflows must fail, and the same arm must be skipped for either of the other actions. An unknown ordinal must fail even when the predicate ignores the action. The CLI checks reject missing and repeated choices and preserve an existing output after either error. [Regression suite](../tests/m2/action_check.py)

GNATprove discharged 115 checks on the selected compiler units, including the intermediate representation contract that every accepted enumeration literal has a position in the declared range. The ledger tests exercise the generated ordinal bounds and Plutus Data decoding. The signed test uses separate locks for `Release` and `Refund` and verifies the script input and collateral after every rejected spend. [IR validation contract](../compiler/ada/compiler-ir-validation.ads) · [Signed network tests](../scripts/m2-testnet-check)

## M4 contract data and pure functions

The escrow-data fixture exercises fixed-length key hashes, ledger integers, a nested optional amount, discriminated records, enum actions and a pure package helper. Native Ada and raw UPLC agreed on twelve typed calls. The serialized script ran through 38 offline Conway cases, including malformed constructor tags, field counts, byte lengths, wrong actions and the minting purpose. Four transactions passed evaluation and 34 failed as expected. The fixture tests the declared escrow data. Signatures, validity intervals and payouts belong to the later transaction-context milestone. [Ada predicate](../tests/m2/fixtures/escrow_data_matches.adb) · [Wire cases](../tests/m2/escrow_data_cases.py)

The composite tests exercise fixed lengths on local bindings and function returns, byte-string redeemers, common and variant fields, inactive field access, and alternatives skipped at runtime. Eight native Ada versus UPLC helper cases check nested calls, positional arguments, overflow, unused arguments, and evaluation inside short-circuit operands. A separate rejection case checks that recursive helpers preserve the previous build output. [Composite tests](../tests/m2/composite_profile_check.py) · [Helper tests](../tests/m2/helper_check.py)

GNATprove checks the layout validation contract in the selected compiler units. Its accepted-layout invariant requires nested components to refer to an earlier parent. Tests exercise strict decoding of active components and errors on evaluated projections into inactive alternatives. [Validation contract](../compiler/ada/compiler-ir-validation.ads) · [Malformed intermediate representation tests](../tests/m1/ir_validation_checks.adb)

## M5 native Ada escrow

The compiler accepts an explicit third spending-context formal. The escrow checks the buyer's authorization and routes the entire value of its own input to the seller before the deadline or back to the buyer at or after it. The native Ada model executes the same policy on typed transaction inputs, outputs, multi-asset values, signers and intervals. The spending target takes its context directly from the ledger. [Policy](../examples/escrow/escrow.adb) · [Ledger interface](../library/cardano-contexts.ads)

From the repository root with the pinned toolchain and offline evaluator on `PATH`:

```sh
alr -n exec -- gnatprove -P examples/escrow/escrow.gpr -u escrow.adb --mode=prove --level=1 --checks-as-errors=on
alr -n exec -- python3 tests/m2/context_frontend_check.py
alr -n exec -- python3 tests/m5/context_check.py
alr -n exec -- python3 tests/m5/wire_context_check.py
alr -n exec -- python3 tests/m5/escrow_ledger.py
```

The native/UPLC suite compares the policy on 25 transactions, including an exclusive upper bound exactly at the deadline, a missing signer, an incorrect recipient, a changed asset quantity and two script inputs claiming one payout. The wire suite exercises the serialized wrapper with malformed transaction data and checks how the payout query behaves under negation. The offline Conway suite evaluates the generated envelope with ledger-produced contexts, including distinct policies issuing tokens of the same name. [Native and UPLC cases](../tests/m5/context_check.py) · [Wire cases](../tests/m5/wire_context_check.py) · [Conway ledger cases](../tests/m5/escrow_ledger.py)

The selected compiler proofs include an intermediate-representation invariant requiring an explicit context formal for a context query. The separate escrow source proof checks termination and run-time obligations under the Ada library's query interface. The differential and ledger tests exercise the implementations of those queries and the emitted bytes. In the signed network suite the ledger must reject a transaction listing the buyer without the matching key witness, and the script must reject a transaction authorized only by the seller. [Signed tests](../tests/m2/testnet/escrow.py)

## M6 minting policies

The `plutus-v3-minting` target applies the deployment’s byte-string parameters and decodes the redeemer and minting purpose from a Plutus V3 script context. The example authorizes the issuer to mint or burn exactly one unit of its configured asset name per transaction. [Policy](../examples/minting/issued_token.adb) · [Wrapper](../compiler/ada/compiler-minting.adb)

```sh
alr -n exec -- gnatprove -P examples/minting/minting.gpr -u issued_token.adb --mode=prove --level=1 --checks-as-errors=on
alr -n exec -- python3 tests/m6/mint_context_check.py
alr -n exec -- python3 tests/m6/mint_ledger.py
```

The source proof covers termination and run-time checks under the library query interface. The native Ada, raw UPLC and serialized-policy suite compares the same mint and burn decisions across all three execution paths. It also checks malformed wire data, strict purpose and redeemer decoding, deployment parameter widths and preservation of previous output after a rejected build. The offline Conway suite exercises a ledger-generated context, including unrelated policies and competing assets under the policy being tested. [Native and wire checks](../tests/m6/mint_context_check.py) · [Ledger checks](../tests/m6/mint_ledger.py)

## M6 proposing evidence

At reviewed commit `9bff47f65183c8a33ddea4468d011109beb82b8b`, the six-purpose validator compiled to Plutus V3 script hash `48e4e0b80e004783a7c445cc9271b5839eb47c15669366278c91c4c2`. A disposable Conway network installed that hash as its constitution guardrail and confirmed signed transactions invoking all six purposes. Transaction `b385b736bb33e3cea54bdc6051a22f0df67fd216d01700cdab0dc891c3cb2212` invoked the proposing handler for a protocol parameter update. [Signed test at the reviewed commit](https://github.com/dulritun/spark-cardano/blob/9bff47f65183c8a33ddea4468d011109beb82b8b/tests/m6/signed_purposes.py)

Public Preview (network magic 2, protocol 11.0) confirmed signed transactions invoking this script for minting, spending, rewarding, certifying and voting. This accounts for five of its six purposes. The signed abstention on an information action was included in block 4,931,294 and exercised the voting handler. [Public vote transaction](https://preview.cardanoscan.io/transaction/065661d6e779e3e069470c13067e76c7dd746d7a0a21a04b4f16d39ec9340812)

For proposing, Preview's Ogmios `evaluateTransaction` evaluated three unsigned protocol-parameter proposals. Each supplied a synthetic input at output index zero of a transaction ID made up of 32 `01` bytes, with 200,000,000,000 lovelace. Each result identifies the proposing witness at index zero. The digests are SHA-256 hashes of the evaluated CBOR. [Transaction fixtures at the reviewed commit](https://github.com/dulritun/spark-cardano/blob/9bff47f65183c8a33ddea4468d011109beb82b8b/tests/m6/purpose_ledger.py)

| Shared-script proposal case | Public Phase 2 result | Evaluated CBOR SHA-256 |
| --- | --- | --- |
| Redeemer 5 with issuer listed as a required signer | Accepted, 25,234,119 CPU steps and 93,355 memory units | `250af69aa9b2131678d6a2cd206f004556b67d17277c36d7a805392d6c0403fe` |
| Wrong redeemer (6) | Rejected, Ogmios code 3012 | `89919d7aa21286dae6ba832527d2273650448ac7ed3e17a1cb0c58b271641867` |
| Issuer absent from required signers | Rejected, Ogmios code 3012 | `c312e6b2de62688664c54d28199f7194ea52eac2cc915fee6f6e4363ee7cfa43` |

Signed public inclusion of the M6 proposing handler remains unverified. At verification time Preview's constitution selected guardrail `e8d81a081e3e04243ceccbce2e05721826a640d6cdc835b8ec502857` for protocol parameter changes and treasury withdrawals. Those proposal types use the guardrail selected by the network. The proposed one-time exception concerns this remaining signed inclusion check for the reviewed script. [CIP-1694 guardrails script](https://cips.cardano.org/cip/CIP-1694#guardrails-script)
