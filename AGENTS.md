# Repository Guidelines

## Project Structure

`README.md` describes the project’s goal of an Ada/SPARK compiler and smart contract development toolchain targeting Cardano’s Untyped Plutus Core (UPLC). M0 exercises the native toolchain with a SPARK fixture in `src/`, a smoke test in `tests/`, and a negative proof control in `tests/proof_negative/`. When adding the compiler, document its entry point and tests in the README.

## Development and Verification

Follow the pinned toolchain setup in the README and run `alr -n exec -- sh scripts/m0-check all` for the build, smoke test, and proof controls. For documentation changes, use these checks from the repository root:

- `git status --short` lists edited and untracked files. Check that every intended file appears.
- `git diff --cached` shows the staged patch for review.
- `git diff --cached --check` flags whitespace errors in staged changes.

Keep required toolchain versions and exact build, run, and test commands in the README. Verify changes to those commands from a clean checkout.

## Style and Testing

Follow the README’s terminology and capitalization, including Ada/SPARK, Cardano, and UPLC. Use descriptive Markdown headings and backticks for commands and paths. No source indentation standard, formatter, test naming convention, or coverage threshold has been established.

For a compiler change, include a small input program and its expected result. For a rejected input, specify the expected diagnostic so reviewers can verify the behavior.

## Verification for AI-Assisted Changes

Identify the requirement a change implements before editing compiler behavior. Run the relevant tests and, for changes affecting SPARK contracts or proof obligations, run the proof controls. Report the commands used, their results, any unproved obligations, and any checks skipped. Limit proof claims to the properties and code actually verified.

## Public Repository Content

Track `AGENTS.md`, `.gitignore`, the Alire manifest (`alire.toml`), `*.gpr` project files, and CI workflows in `.github/workflows/`. Keep the generated `alire/alire.lock` ignored. Pin toolchain versions and any dependency or index revisions used by the build in tracked configuration or documentation. Commit architecture documents, requirements, and verification plans alongside the changes they describe. Keep `.codex/` local for now and exclude generated build and proof artifacts. Review the staged patch for credentials, personal information, private contacts, and proprietary material before publishing.

## Commits and Pull Requests

Use a short, descriptive commit subject such as `Document compiler prerequisites`. In the pull request, explain what changed, why it matters, and how you verified it. Link a related issue when one exists.
