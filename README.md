# spark-cardano
This project aims to build a high-assurance Ada/SPARK toolchain targeting Cardano’s Untyped Plutus Core (UPLC). The M1 prototype compiles a small Ada/SPARK subset to a closed textual function for evaluation with Plutus’s CEK interpreter.

## Toolchain setup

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

## Compile and run a function

Use Python 3.9 or later with the GNAT environment above. This example compiles the [increment fixture](tests/m1/fixtures/increment.adb), applies it to six and evaluates the generated program. The installer verifies the digest of the Plutus 1.73.0.0 executable for Apple Silicon macOS or x86-64 Linux.

```sh
sh scripts/m1-setup-uplc "$m0_tools/uplc-bin"
export PATH="$m0_tools/uplc-bin:$PATH"
example_dir=$(mktemp -d)
alr -n exec -- scripts/spark-cardano tests/m1/fixtures/increment.adb -o "$example_dir/increment.uplc"
printf '%s\n' '(program 1.0.0 (con integer 6))' > "$example_dir/six.uplc"
uplc apply "$example_dir/increment.uplc" "$example_dir/six.uplc" -o "$example_dir/run.uplc"
uplc evaluate --input-format textual --builtin-semantics-variant G -i "$example_dir/run.uplc"
```

The result is `(con integer 7)`. Omit `-o` to write UPLC to stdout. A rejected input exits nonzero and preserves any existing output file. Run the differential tests and source proof from the same environment.

```sh
alr -n exec -- scripts/m1-check
```

## Ada/SPARK compiler port

The first Ada implementation accepts a standalone unary `Integer` function with a single statement of the form `return Parameter + Literal;`. The decimal literal can range from zero through 2,147,483,647. For example, the [increment fixture](tests/m1/fixtures/increment.adb) contains `return Value + 1;`. Build the Ada compiler, select it with the same public CLI, and run its differential and proof checks.

```sh
alr -n exec -- gprbuild -p -P compiler/ada/ada_compiler.gpr
alr -n exec -- scripts/spark-cardano --backend ada tests/m1/fixtures/increment.adb -o "$example_dir/increment.uplc"
alr -n exec -- scripts/m1-check --backend ada
```

The Python command runs the pinned GNAT legality check and writes the output. With `--backend ada`, Ada code parses the checked source, resolves its parameter and emits the UPLC. The default Python implementation supports the full M1 subset described below.

## M1 source and target profiles

Supply one standalone function body in its GNAT filename, such as `increment.adb` for `Increment`, without a separate specification. Use printable ASCII, tabs and ordinary line endings. GNAT checks Ada legality before the project-owned frontend checks subset membership.

| Construct | Supported form |
| --- | --- |
| Types and parameters | Predefined `Integer` and `Boolean`. Parameters use mode `in`, which may be implicit. The body may declare `with SPARK_Mode`. |
| Values and bindings | Decimal integer and Boolean literals, parameter references, and named local constants initialized in declaration order. |
| Expressions | Unary signs, addition, subtraction, integer comparisons, Boolean equality and inequality, `not`, `and then`, `or else`, and parentheses. |
| Control flow | A single `return`, or an `if … then … else … end if` whose branches each return. Branches may contain nested returning conditionals. |

The source profile uses signed 32-bit `Integer` and `Integer'Base`, Ada 2022, and strict overflow checking (`-gnato11`). An evaluated dynamic arithmetic operation checks its own result, including an intermediate whose final expression would fit. The frontend rejects static integer intermediates outside this range. Untaken branches and skipped Boolean operands remain unevaluated.

The compiler emits UPLC 1.0.0 using `addInteger`, `subtractInteger`, `equalsInteger`, `lessThanInteger`, `lessThanEqualsInteger`, `ifThenElse`, and `trace`. Apply arguments in declaration order using the declared types and integer range. On overflow the term traces `spark-cardano:integer-overflow` and evaluates an explicit UPLC error. The CLI exposes this marker with `--trace-mode Logs`. Textual CEK evaluation is the M1 endpoint. Ledger calling conventions, serialization and execution budgets are outside this profile.
