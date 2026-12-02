# spark-cardano
A high-assurance Ada/SPARK compiler and smart contract development toolchain targeting Cardano’s Untyped Plutus Core (UPLC).

## M0 development checks

The current code is a toolchain smoke test. It does not compile Ada to UPLC yet. The SPARK fixture is in `src/`, the executable test is in `tests/`, and the deliberately unproved fixture is isolated in `tests/proof_negative/`.

Install [Alire 2.1.1](https://github.com/alire-project/alire/releases/tag/v2.1.1) and put `alr` on `PATH`. From the Git checkout, set up an isolated toolchain and run the checks. The setup pins GNAT 16.1.0, the Alire package `gprbuild` 26.0.1, and GNATprove 16.1.0. On macOS, the native build also requires Xcode Command Line Tools.

```sh
m0_tools=$(mktemp -d)
m0_tools=$(cd "$m0_tools" && pwd -P)
sh scripts/m0-setup "$m0_tools"
export ALIRE_SETTINGS_DIR="$m0_tools/settings"
export PATH="$m0_tools/prover/bin:$PATH"
alr -n exec -- sh scripts/m0-check all
```

Use `build` instead of `all` to build only, `test` to build and run the smoke test, or `proof` and `proof-negative` to run the proof controls separately. To run the built test directly, use `./bin/m0_smoke`. See [the M0 verification record](docs/verification.md) for the expected results and current evidence.
