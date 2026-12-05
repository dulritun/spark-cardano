# Test and benchmark a validator

`spc test` compiles a GPR entry and checks examples and generated transactions against the pinned offline Conway ledger. `spc bench` reports Plutus CPU steps, memory units and serialized script size. Install the project toolchain, UPLC and Cardano CLI and protocol fixtures as described in the README. These commands use synthetic UTxOs and public test identities.

```sh
alr -n exec -- spc test examples/ledger-tests/ledger_matches.py --seed 42 --cases 32
alr -n exec -- spc test examples/ledger-tests/mint_policy.py --seed 13 --cases 32
alr -n exec -- spc bench examples/ledger-tests/mint_policy.py
alr -n exec -- spc test examples/ledger-tests/multi_purpose.py --seed 41 --cases 24
alr -n exec -- spc bench examples/ledger-tests/multi_purpose.py
```

An author suite is trusted local Python code. It declares a GPR project path relative to the suite, the entry name, and a property defined independently of the Ada implementation. The multi-purpose example checks that the same compiled script requires its issuer's approval and the correct action for each invocation. [Spending suite](../examples/ledger-tests/ledger_matches.py) · [Minting suite](../examples/ledger-tests/mint_policy.py) · [Six-purpose suite](../examples/ledger-tests/multi_purpose.py)

| Suite member | Meaning |
| --- | --- |
| `PROJECT`, `ENTRY` | Project path and Ada entry to compile. |
| `PURPOSE`, `PARAMETERS` | Select `spend` (default), `mint`, `withdraw`, `certify`, `vote`, `propose`, or `multi`. Supply any byte deployment parameters in declaration order. |
| `EXAMPLES` | Optional list of JSON-compatible samples for named policy behavior and boundary cases. Use `--cases 0` to run only these samples. |
| `generate(rng)` | Produces one JSON-compatible sample using the seeded random source passed by the runner. |
| `shrink(sample)` | Yields simpler samples in preferred order. Make the reductions finite and preserve the suite’s input domain. |
| `transaction(sample)` | Returns a Cardano detailed-schema `redeemer` and the explicit `expected` decision (`"accepted"` or `"rejected"`). Any role may include a list of synthetic required signer hashes in `signers`. |
| `BENCHMARKS` | A dictionary mapping workload names to accepted samples. Each row is measured on the actual serialized script. |

A `multi` suite builds its entry once. Each transaction supplies its own `purpose` from the six ledger roles below. For a single-purpose suite the field is optional and must match the suite when supplied. All fixtures use the pinned Conway ledger parameters and a synthetic testnet input.

`PARAMETERS` uses the compiler's `--param-bytes` deployment convention. Match the report's `scriptHash` against the script you intend to deploy. Applying parameters to a CIP-57 blueprint uses the separately documented `--param-data-bytes` convention.

| Transaction purpose | Optional fixture fields and defaults |
| --- | --- |
| `spend` | `datum` supplies an inline Cardano detailed-schema datum. The default input has no datum. |
| `mint` | `quantity` is a nonzero signed 64-bit integer (default 1). Negative quantities burn tokens. `asset_name` is 0–32 bytes of lowercase hex (default `01`). |
| `withdraw` | `amount` is the unsigned lovelace amount in the script reward withdrawal (default 0). |
| `certify` | `certificate` selects the script stake credential's `deregister` (default) or `register` certificate. |
| `vote` | `voter` selects a `drep` (default) or `committee` script credential voting yes on a synthetic governance action. |
| `propose` | `proposal` selects a `parameters` update (default) or a `treasury` withdrawal under the script's governance guardrail. |

For a failing generated case, the runner repeatedly tries the author's reductions and accepts a smaller case only when it reproduces the same mismatch. It stops when no remaining reduction reproduces it. The JSON output contains the original and minimized cases, seed and script hash. A policy mismatch exits with status 1. Build failures, malformed fixtures and budget exhaustion exit with status 2.

Capture a failure, replay the minimized input, fix the validator, then run the same replay to verify the fix. Use a shell inside Alire when redirecting so its initialization messages stay outside the JSON file.

```sh
alr -n exec -- sh -c 'spc test ./my_suite.py --seed 817 > failure.json'
alr -n exec -- spc test ./my_suite.py --replay failure.json
```

Replay checks the entry, purpose and SHA-256 digests of the suite file, protocol parameters and era history. Keep the suite and ledger profile fixed while editing the validator. The script hash in the report identifies the original build and can change when the fix is compiled. Reports missing a required digest must be regenerated.

The suite digest covers the exact bytes of the Python file passed to `spc test`. If that file imports test helpers or reads separate fixtures, pin those dependencies in version control alongside the suite so their behavior can be reproduced.

The benchmark output includes the script hash, profile digests and `transactionPurpose`, CPU steps and memory for every workload. A minimized failure preserves both its ledger role and its decision mismatch. Compare measurements for matching workloads and protocol profiles. These offline fixtures measure Plutus execution. The signed node tests additionally exercise key witnesses, ledger admission and inclusion in blocks.
