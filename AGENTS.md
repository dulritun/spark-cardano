# Repository Guidelines

## Project Structure

`README.md` describes the Ada/SPARK subset and UPLC target. M0 exercises the native toolchain with a SPARK fixture in `src/`, a smoke test in `tests/`, and a negative proof control in `tests/proof_negative/`. The M1 compiler entry point is `scripts/spark-cardano`. Its default Ada frontend, validator and lowering live in `compiler/ada/`, with native and UPLC differential fixtures in `tests/m1/`.

## Development and Verification

Follow the pinned toolchain setup in the README. Run `alr -n exec -- sh scripts/m0-check all` for the native baseline and `alr -n exec -- scripts/m1-check` for the compiler fixtures, differential execution and source proof. For documentation changes, use these checks from the repository root:

- `git status --short` lists edited and untracked files. Check that every intended file appears.
- `git diff --cached` shows the staged patch for review.
- `git diff --cached --check` flags whitespace errors in staged changes.

The default M1 check also exercises malformed intermediate code and runs GNATprove on the selected Ada compiler units. Use `alr -n exec -- scripts/m1-check --backend python` for the same execution and rejection cases against the original Python compiler.

Both `spc` and `spark-cardano` are on the Alire environment’s `PATH`. Run `alr -n exec -- scripts/project-check` for project entry selection, public CLI compatibility and project output preservation.

For the Plutus V3 spending target, use the README's pinned Cardano CLI setup and run `alr -n exec -- scripts/m2-check` to exercise the serialized script at the Conway ledger's script-evaluation boundary.

Keep required toolchain versions and exact build, run, and test commands in the README. Verify changes to those commands from a clean checkout.

## Style and Testing

Use the [project coding standards](.agents/skills/spark-cardano-coding-standards/SKILL.md) for source file headers across the repository and for Ada/SPARK conventions.

Use **SPARK for Cardano** for the project name in prose, **Ada** and **SPARK** for the languages, and `spc` for the compiler command. The GitHub repository and the long command name are both `spark-cardano`. Follow the README’s capitalization for Cardano and UPLC. Use descriptive Markdown headings and backticks for commands and paths. No source indentation standard, formatter, test naming convention, or coverage threshold has been established.

For a compiler change, include a small input program and its expected result. For a rejected input, specify the expected diagnostic so reviewers can verify the behavior.

## Verification for AI-Assisted Changes

Identify the requirement a change implements before editing compiler behavior. Run the relevant tests and, for changes affecting SPARK contracts or proof obligations, run the proof controls. Report the commands used, their results, any unproved obligations, and any checks skipped. Limit proof claims to the properties and code actually verified.

### Aiken comparison before merge

For each PR that changes on-chain behavior, datum or redeemer encoding, or compiler lowering that can affect a validator, automatically run an independent Aiken comparison against the candidate commit. Extend the matching reference in the workspace’s `private/comparisons/` directory, or add one for a new feature. For changes with no effect on a validator, record “Aiken comparison not applicable” in the PR and give the reason.

Build both validators from source. Pin the Aiken compiler, any libraries it uses, and the ledger evaluator and protocol profile. Express the same policy and intended on-chain encoding in both languages. Write down the expected outcome for each shared case before comparing results. Run both serialized scripts on equivalent transactions with the same datum, redeemer and relevant context. Cover successful paths, rejected actions, boundary values and malformed inputs affected by the change.

Keep the reference source, rerun command and detailed results in the private comparison directory. In the PR, record the tested commit, tool versions, script hashes, case counts and any differences. Include script size, CPU and memory when evaluating a cost change. Investigate disagreements against the specified behavior. Document intentional differences with a regression case and rationale. Keep the PR open while an applicable comparison is pending or a difference is unexplained.

The offline comparison can run alongside Daybreak Blue and Ubuntu CI. Run the signed local and public Preview stages in the order specified below.

### Automatic Daybreak Blue review after major milestones

As soon as a major milestone is implemented, automatically launch a fresh Daybreak Blue sub-agent (`gpt-daybreak-blue-latest`) from the implementation chat for a read-only security scan and code review. The review can run in parallel with testing. Apply this rule to completed roadmap milestones and substantial features such as a new validator handler, on-chain data decoder, authorization rule, or change to compiler lowering that affects checked behavior.

Give the reviewer the milestone scope, base and candidate commit SHAs, and available test and proof results. Ask it to inspect the diff and affected code paths and report findings by severity and file location, along with what it verified and any gaps. Save the report under `.codex/reports/` and summarize the result and reviewed SHA in the PR.

Resolve merge-blocking findings before merge and have Daybreak Blue recheck fixes and any subsequent security-relevant changes. If the reviewer is unavailable, report the review as pending and keep the milestone PR open until the review is complete.

## Public Repository Content

Track `AGENTS.md`, `.gitignore`, the Alire manifest (`alire.toml`), `*.gpr` project files, and CI workflows in `.github/workflows/`. Keep the generated `alire/alire.lock` ignored. Pin toolchain versions and any dependency or index revisions used by the build in tracked configuration or documentation. Commit architecture documents, requirements, and verification plans alongside the changes they describe. Keep `.codex/` local for now and exclude generated build and proof artifacts. Review the staged patch for credentials, personal information, private contacts, and proprietary material before publishing.

## Commits and Pull Requests

Use a short, descriptive commit subject such as `Document compiler prerequisites`. In the pull request, explain what changed, why it matters, and how you verified it. Link a related issue when one exists.

### Required checks before merge

Every pull request must pass the required GitHub `verify` check and satisfy branch protection before merging into `main`.

For a website-only PR, `Check website` must also pass. These PRs may change the static site under `website/`, assets used only by the site, and its dedicated Pages workflow. They do not require signed Cardano network tests. This policy applies to the initial website release in PR #37, which also records the policy here.

All other PRs must pass both Cardano network stages below in order. Any change that can affect on-chain behavior, script generation, datum or redeemer encoding, or ledger interaction requires both stages, including when combined with website changes. Exercise the behavior changed by the PR. For other documentation-only changes, use the existing signed lock-and-spend test.

1. **Local Cardano network.** Build from the candidate commit and run `alr -n exec -- scripts/m2-testnet-check` on a disposable Conway node. Confirm the expected ledger outcomes locally before starting the public test.
2. **Public Cardano Preview testnet.** Run the same ledger scenarios with the same compiled scripts on the live Preview network (network magic `2`) using test ADA. Confirm successful transactions on-chain. For an expected rejection, record the Preview evaluation or submission result.

Record the tested commit, local results, and public Preview evidence in the PR, including transaction IDs for confirmed transactions. Keep the PR open until both stages pass for the code being merged.

#### One-time M6 exception for the proposing handler

For the M6 implementation at `9bff47f65183c8a33ddea4468d011109beb82b8b`, the maintainer may accept the following evidence for the proposing handler of script `48e4e0b80e004783a7c445cc9271b5839eb47c15669366278c91c4c2`. This exception applies only to signed public Preview inclusion of that handler.

- Record the confirmed, signed disposable Conway proposal that executed this script as its constitutional guardrail.
- Record public Preview phase-2 evaluations of the same script for an approved proposal, a wrong action, and a missing required signer. Identify the supplied transaction inputs and expected outcomes.
- At M6 merge review, query Preview’s active constitution and record its guardrail hash alongside the candidate hash. If Preview selects the candidate, run the signed public proposal test. Otherwise record **signed public proposing unverified** in the M6 PR and milestone record.

The M6 PR must also supply signed local and public evidence for the other five purposes, its independent Aiken results, its Daybreak Blue review, and a passing required GitHub `verify` check. The [M6 proposing evidence](docs/verification.md#m6-proposing-evidence) records the candidate covered by this exception.
