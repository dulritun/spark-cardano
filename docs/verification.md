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
| Frontend and dependency decisions | Open | No frontend is selected or linked. Review the exact version, license terms, and dependency tree before adopting one. Project licensing remains undecided. |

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

Alire and GPRbuild are external build tools. GNAT compiles the native fixture, which uses the GNAT Ada runtime for normal execution. GNATprove and cvc5 are external proof tools. The Plutus evaluator is an external test oracle. No third-party tools, source, or fixtures are bundled. Review the GNAT runtime and any selected frontend or copied artifact before distribution. No project license is selected here.

## M1 verification

The M1 compiler uses a project-owned Python standard-library parser for the documented subset. The driver first checks the standalone source with GNAT. The parser resolves names and constructs typed, scoped expressions. Lowering erases types, emits checks for dynamic arithmetic and delays conditional alternatives. The supported source and target profiles are in the [README](../README.md#m1-source-and-target-profiles).

Run `alr -n exec -- scripts/m1-check` with the pinned GNAT toolchain and the external Plutus evaluator on `PATH`. The test builds the Ada fixtures with enabled assertions and strict overflow checks. It compiles the same bodies to UPLC, applies all arguments and compares the native and CEK outcomes against the expected result. An expected target overflow requires the compiler’s trace marker and the evaluator’s explicit error. The tests also exercise rejected input and output preservation.

The proof run uses the actual `Increment` body with a [proof-only specification](../tests/m1/proof/increment.ads). Under `Value < Integer'Last`, the named postcondition requires `Increment'Result = Value + 1`. The executable differential fixture has no precondition, so testing `Integer'Last` reaches the arithmetic operation. The proof covers this source body and specification. Agreement on the tested native and CEK inputs provides separate evidence about translation. General translation correctness and ledger behavior remain open.

| M1 check | Observed result |
| --- | --- |
| Native and CEK execution | Passed on Apple Silicon macOS with Python 3.9.6, GNAT 16.1.0 and Plutus 1.73.0.0. All 46 cases across eight functions matched, including six mapping to seven, both signed bounds, intermediate overflow, eager initialization, comparisons and short-circuit evaluation. |
| Determinism and rejection | Compiling each fixture twice produced identical bytes. GNAT rejected an undefined name. The subset checker rejected multiplication and an out-of-range static intermediate. All three failures preserved the previous artifact. |
| Source proof | GNATprove 16.1.0 with cvc5 discharged four obligations for `Increment` under its proof precondition, including termination, the postcondition, and overflow checks in the body and contract. |
| Hosted Linux CI | Passed on Ubuntu 24.04 for M1 commit `e1661e1`. The M0 proof controls and the M1 differential and proof checks passed on both the [branch run](https://github.com/dulritun/spark-cardano/actions/runs/47001453970) and the [PR run](https://github.com/dulritun/spark-cardano/actions/runs/47001479515). |

## Ada/SPARK addition compiler

Run `alr -n exec -- scripts/m1-check --backend ada` to build the Ada executable, evaluate its generated UPLC, and run GNATprove on the parser and lowering packages. The four fixtures add 0, 1, 12 and 2,147,483,647. The suite checks results at the last safe input and tagged overflow where a larger input exists.

The emitter calculates `Integer'Last - Addend` and places that literal in the UPLC comparison. For every signed 32-bit input and nonnegative source addend, the [SPARK lowering contract](../compiler/ada/addition_lowering.adb) establishes that passing the comparison is equivalent to the mathematical sum fitting in the source range. GNATprove also checks parser indexing, termination and literal accumulation. The external CEK tests exercise the emitted text. This proof scope excludes file I/O and the semantics of the textual UPLC serializer.

On Apple Silicon macOS the Ada backend passed all 15 differential cases, emitted identical bytes on repeated compilation and preserved the previous artifact for all three rejected inputs. GNATprove 16.1.0 discharged all 116 checks in the two compiler packages and all four checks for the separate increment source proof. The default Python backend passed its 46 cases in the same environment.
