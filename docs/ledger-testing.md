# Test and benchmark a validator

`spc test` compiles a GPR entry and checks examples and generated transactions against the pinned offline Conway ledger. `spc bench` reports Plutus CPU steps, memory units and serialized script size. Install the project toolchain, UPLC and Cardano CLI and protocol fixtures as described in the README. These commands use synthetic UTxOs and public test identities.

```sh
alr -n exec -- spc test examples/ledger-tests/ledger_matches.py --seed 42 --cases 32
alr -n exec -- spc test examples/ledger-tests/mint_policy.py --seed 13 --cases 32
alr -n exec -- spc bench examples/ledger-tests/mint_policy.py
```

An author suite is trusted local Python code. It declares a GPR project path relative to the suite, the entry name, and a property defined independently of the Ada implementation. The examples include an arbitrary-precision spending validator and an issuer-controlled minting validator. [Spending suite](../examples/ledger-tests/ledger_matches.py) · [Minting suite](../examples/ledger-tests/mint_policy.py)

| Suite member | Meaning |
| --- | --- |
| `PROJECT`, `ENTRY` | Project path and Ada entry to compile. |
| `PURPOSE`, `PARAMETERS` | `spend` by default, or `mint` with optional byte deployment parameters in declaration order. |
| `EXAMPLES` | Optional list of JSON-compatible samples for named policy behavior and boundary cases. Use `--cases 0` to run only these samples. |
| `generate(rng)` | Produces one JSON-compatible sample using the seeded random source passed by the runner. |
| `shrink(sample)` | Yields simpler samples in preferred order. Make the reductions finite and preserve the suite’s input domain. |
| `transaction(sample)` | Returns a Cardano detailed-schema redeemer and the expected decision (`"accepted"` or `"rejected"`). Spending cases may supply an inline `datum`. Minting cases may supply a nonzero signed `quantity` and a hex `asset_name`. Both may specify synthetic required signer hashes in `signers`. |
| `BENCHMARKS` | A dictionary mapping workload names to accepted samples. Each row is measured on the actual serialized script. |

For a failing generated case, the runner repeatedly tries the author's reductions and accepts a smaller case only when it reproduces the same mismatch. It stops when no remaining reduction reproduces it. The JSON output contains the original and minimized cases, seed and script hash. A policy mismatch exits with status 1. Build failures, malformed fixtures and budget exhaustion exit with status 2.

Capture a failure, replay the minimized input, fix the validator, then run the same replay to verify the fix. Use a shell inside Alire when redirecting so its initialization messages stay outside the JSON file.

```sh
alr -n exec -- sh -c 'spc test ./my_suite.py --seed 817 > failure.json'
alr -n exec -- spc test ./my_suite.py --replay failure.json
```

Replay checks the entry, purpose and SHA-256 digests of the suite file, protocol parameters and era history. Keep the suite and ledger profile fixed while editing the validator. The script hash in the report identifies the original build and can change when the fix is compiled. Reports missing a required digest must be regenerated.

The suite digest covers the exact bytes of the Python file passed to `spc test`. If that file imports test helpers or reads separate fixtures, pin those dependencies in version control alongside the suite so their behavior can be reproduced.

The benchmark output includes the exact script hash plus digests identifying the protocol parameters and era history. Compare CPU and memory only for matching workloads and protocol profiles. These fixtures create one ordinary input and one output. More complex transaction shapes, including escrow payout distributions and governance actions, have dedicated ledger suites. The signed node tests also exercise key witnesses and inclusion in blocks.
