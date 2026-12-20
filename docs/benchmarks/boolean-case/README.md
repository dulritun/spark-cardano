# Ordinary Boolean branches: public paired benchmark

This directory rebuilds four public SPARK for Cardano policies and four fresh Aiken references. One runner evaluates the same transactions for the original SPARK compiler, the protocol 11 Boolean-case compiler, and Aiken. The policies cover an [escrow](../../../examples/escrow/escrow.adb), [minting](../../../examples/minting/issued_token.adb), a [stateful counter](../../../examples/counter/advance_counter.adb), and a [branch-heavy checked integer fixture](../../../tests/m6/boolean_case_validator.adb). The Aiken source is in [aiken/validators](aiken/validators).

## Rerun

From the repository root, install the pinned Ada and Cardano tools using the [main setup instructions](../../../README.md#toolchain-setup) and put Aiken `v1.1.24+bacbeb3` on `PATH`. Run:

```sh
alr -n exec -- python3 docs/benchmarks/boolean-case/run.py --save
```

The command archives baseline commit `5c3977f6ae89c7ee3030c9f53afd12ced56df514`, rebuilds all twelve V3 envelopes in temporary directories, checks protocol 10 artifact compatibility, and replays the cases through cardano-cli's offline Conway evaluator. It writes [results.json](results.json). Each result records script hashes, envelope bytes, hashes of the Aiken, SPARK policy and evaluator sources, expected and observed decisions, CPU steps, memory units, and the script execution fee for accepted cases. A rejected case has no cost because the CLI does not return its budget.

The runner requires GNAT 16.1.0, Aiken `v1.1.24+bacbeb3`, cardano-cli 11.7.0.0, and UPLC 1.73.0.0. It checks the pinned protocol 10 and era-history SHA-256 values, then changes only the protocol major from 10 to 11 in a temporary profile. The generated protocol 11 profile has SHA-256 `1fd57aa97b2b08da18de5cbac0ceafac08bab4c1fad6daeb28abf9544f978b3c`. All three scripts in each case use that one profile, evaluator, transaction fixture, and cost model. This is a controlled protocol 11 offline comparison, not a claim that the profile was captured from a live network running protocol 11.

## Protocol 10 compatibility

The optimized compiler defaults to protocol 10. For all four policies its default envelope is byte-identical to the baseline compiler's envelope. `--protocol-major 11` is required to enable direct Boolean `case` lowering for a Plutus V3 or blueprint target. The older Hydra and textual UPLC targets reject that flag. The ordinary [Conway portfolio](../README.md) remains the protocol 10 comparison with Aiken.

## Protocol 11 results

The table selects one accepted transaction per policy. `B` is baseline SPARK, `O` is optimized SPARK, and `A` is the new Aiken reference. Bytes count decoded envelope `cborHex`. Fee is the **script execution component** in lovelace, computed as `ceil(steps × priceSteps + memory × priceMemory)` using the same protocol profile. It excludes transaction size, deposits, and fixed fees. [results.json](results.json) contains every accepted case and invalid decision.

| Policy and accepted case | Build | Bytes | CPU steps | Memory units | Script fee |
| --- | --- | ---: | ---: | ---: | ---: |
| Branches, datum 1 / action 2 | B | 666 | 19,825,171 | 71,759 | 5,570 |
| | O | 642 | 18,696,877 | 67,553 | 5,246 |
| | A | 300 | 7,180,960 | 24,700 | 1,943 |
| Escrow, 10 ADA release | B | 2,004 | 81,536,901 | 268,112 | 21,349 |
| | O | 1,980 | 80,596,656 | 264,607 | 21,079 |
| | A | 1,026 | 65,189,427 | 171,727 | 14,609 |
| Mint, one token | B | 767 | 21,436,220 | 77,796 | 6,035 |
| | O | 751 | 20,872,073 | 75,693 | 5,873 |
| | A | 441 | 12,087,168 | 37,800 | 3,053 |
| Counter, first increment | B | 1,346 | 66,823,105 | 203,886 | 16,583 |
| | O | 1,326 | 66,070,909 | 201,082 | 16,367 |
| | A | 693 | 52,075,229 | 141,527 | 11,921 |

Across the 12 accepted cases, the optimized SPARK compiler saved 1.07–5.98% CPU steps and 1.11–6.16% memory versus baseline SPARK. Script execution fees fell 1.10–6.11%; no measured accepted case regressed. All 29 cases had matching decisions across the three builds: 28 selected fixtures plus the mint helper's wrong-spending-purpose case. Rejected cases include signer, payout, quantity, continuation, and integer-overflow boundaries. The runner checks the checked-overflow marker and requires identical evaluator failure traces for baseline and optimized SPARK in all 17 rejected cases. Aiken remained smaller and cheaper than optimized SPARK in every measured accepted case. These Aiken references are newly authored for this public suite; their absolute costs may differ from the earlier private 19-pair portfolio.

The separate LMS experiment uses a specialized verifier intrinsic and a different workload. Its 12.08% verifier fee reduction versus an Aiken challenge entry does not describe this ordinary-contract optimization.
