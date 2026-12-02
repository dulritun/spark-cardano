# M0 verification record

M0 establishes build, test, and proof checks. It does not implement Ada-to-UPLC translation or verify a compiler or ledger script.

## Observed results

| Check | Status | Evidence |
| --- | --- | --- |
| Checkout audit | Pass | `git rev-parse --show-toplevel`, `git remote get-url origin`, and `git status --short --branch` confirmed the `dulritun/spark-cardano` checkout and its clean documentation baseline at `3315551`. `git check-ignore alire/alire.lock` confirmed the generated lockfile is ignored. No implementation or verification plan was present at the baseline. |
| Native build and smoke test | Pass on Apple Silicon macOS 27.0 | Used a fresh source-only copy of the baseline plus the M0 files and an isolated tool installation. `sh scripts/m0-setup` and `alr -n exec -- sh scripts/m0-check all` completed. Increment returned 7 for 6 and `Integer'Last` for `Integer'Last - 1`. Both `Integer` and its base type ranged from −2147483648 to 2147483647. `(Integer'Last + 1) + (-1)` raised `Constraint_Error` despite its mathematical result being representable. |
| Proof controls | Pass on Apple Silicon macOS 27.0 | GNATprove discharged four checks, including the `Increment` postcondition and both overflow checks. The separate valid SPARK `Negate` fixture reported `postcondition might fail` at `m0_negative.ads:3:19` and exited 1. The wrapper succeeded only after recognizing the expected diagnostic and exit status. |
| Linux CI | Pending | `.github/workflows/m0.yml` parses, its Bash commands pass syntax checks, and the pinned Linux Alire archive matches its expected digest and layout. The Ubuntu 24.04 runner and hosted workflow have not been exercised. |
| External UPLC probe | Pass on Apple Silicon macOS 27.0 | The published executable from Plutus `1.73.0.0` (revision `889179340895f53f3fbf00502d220fedfbb5b737`) returned `(con integer 7)` for the probe below. |
| Frontend and dependency decisions | Open | No frontend is selected or linked. Review the exact version, license terms, and dependency tree before adopting one. Project licensing remains undecided. |

## Reproduce the native checks

Run the isolated setup in the [README](../README.md) from a checkout without build outputs. The tested tools were Alire `2.1.1`, `gnat_native=16.1.0`, `gprbuild=26.0.1` (binary reports `26.0.0`), and GNATprove FSF `16.1.0` with its bundled cvc5 `1.3.2`. The setup script pins the Alire index at `1e7ca95ddc292ef3b496c35b6e4df7a96d8c5fe9`. The GPR projects use Ada 2022, enabled assertions, and strict overflow checks for code and assertions (`-gnat2022 -gnata -gnato11`).

The proof commands are in `scripts/m0-check`. The proof scope is the `M0_Increment` unit under its stated precondition. Neither that proof nor the native execution test covers a future translator.

## Frontend and target

Evaluate Libadalang behind a project-owned adapter. Its syntax tree and name/type queries can feed the adapter, but GNAT should check Ada legality and the project must check subset membership separately. Before adoption, test three small fixtures covering legal supported Ada, illegal Ada, and legal but unsupported Ada. [Libadalang user manual](https://docs.adacore.com/live/wave/libadalang/html/libadalang_ug/introduction.html)

Keep the [Plutus release](https://github.com/IntersectMBO/plutus/releases/tag/1.73.0.0) CLI outside the project as an independent reference process. For the observed run, the SHA-256 of `uplc-aarch64-darwin-ghc96` matched `33315d00f80f8e2e4071ea26dfe7b54a93cbd4ff1a7d055028dd42f44347efd0`. With that executable on `PATH` as `uplc`, run:

```sh
printf '%s\n' '(program 1.0.0 [(lam x x) (con integer 7)])' |
  uplc evaluate --input-format textual --builtin-semantics-variant G
```

This is a textual UPLC `1.0.0` probe with no builtins. It does not select the M1 builtin allowlist or a ledger language or cost profile.

Alire and GPRbuild are external build tools. GNAT compiles the native fixture, which uses the GNAT Ada runtime for normal execution. GNATprove and cvc5 are external proof tools. The Plutus evaluator is an external test oracle. No third-party tools, source, or fixtures are bundled. Review the GNAT runtime and any selected frontend or copied artifact before distribution. No project license is selected here.

Before starting M1, run the Linux checks and confirm the source arithmetic and target profiles. Then translate one bounded integer function and compare its normal result and one designated arithmetic failure against native GNAT and the pinned evaluator.
