# [<img src="docs/assets/spark-keycap-icon.svg" width="40" height="40" alt="View full Keycap logo">](docs/assets/spark-ada-arrow-keycap.png) SPARK for Cardano

SPARK for Cardano compiles a subset of Ada/SPARK to Untyped Plutus Core (UPLC) for Cardano smart contracts. The compiler is written in Ada, and the project uses GNATprove to verify selected SPARK components. By default, `spc` emits closed textual UPLC. It can also package a predicate over an integer, byte-string, or record datum and an integer, byte-string, or enumeration redeemer as a Plutus V3 spending validator. A minting policy can read its own policy ID, test the quantity being issued or burned, and require a deployment-configured signer.

## License

The compiler and other project-owned source files are licensed under the [Apache License, Version 2.0](LICENSE).

### Permission for generated validators

The SPARK for Cardano copyright holders grant you additional permission to use, copy, modify, sublicense, and distribute project-owned code that the compiler embeds in a generated validator, including its spending wrapper and arithmetic checks. You may distribute that code as part of the validator under terms of your choice, in textual or serialized form, without including the compiler's license or notices. You choose the license for your own validator source. Third-party material remains subject to its own license.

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

## Compile a project entry with `spc`

`spc` is the short name for `spark-cardano`. The command requires Python 3.9 or later for its launcher and uses the Ada compiler by default. After the toolchain setup above, run this example from the compiler checkout to build the `Increment` entry from the included [contracts project](tests/project/contracts.gpr).

```sh
alr -n exec -- spc build tests/project/contracts.gpr --entry Increment -o increment.uplc
```

To use the compiler from your own project directory, activate the compiler checkout’s Alire environment once in your shell.

```sh
eval "$(alr -n -q printenv --unix)"
cd /path/to/your/project
spc build contracts.gpr --entry Increment -o increment.uplc
```

The project supplies the source list and unit naming rules, including those in imported projects. `--entry` names one standalone Ada function and ignores letter case. The default Ada backend supports the M1 scalar profile, ledger integers, byte strings, record and variant datums, enumeration redeemers, and pure package functions described below. The default output is one textual UPLC function. Omit `-o` to write it to stdout. Run `spc build --help` for the options.

Project lookup uses temporary build directories. If a project explicitly sets `Externally_Built` to `"false"` and names an absolute build directory, that directory must already exist.

## Compile and run a function

Use Python 3.9 or later for the command-line wrapper and test harness, together with the GNAT environment above. The wrapper checks the input with GNAT and builds the Ada compiler incrementally. This example compiles the [increment fixture](tests/m1/fixtures/increment.adb), applies it to six and evaluates the generated program. The installer verifies the digest of the Plutus 1.73.0.0 executable for Apple Silicon macOS or x86-64 Linux.

```sh
sh scripts/m1-setup-uplc "$m0_tools/uplc-bin"
export PATH="$m0_tools/uplc-bin:$PATH"
example_dir=$(mktemp -d)
alr -n exec -- spc tests/m1/fixtures/increment.adb -o "$example_dir/increment.uplc"
printf '%s\n' '(program 1.0.0 (con integer 6))' > "$example_dir/six.uplc"
uplc apply "$example_dir/increment.uplc" "$example_dir/six.uplc" -o "$example_dir/run.uplc"
uplc evaluate --input-format textual --builtin-semantics-variant G -i "$example_dir/run.uplc"
```

The result is `(con integer 7)`. Omit `-o` to write UPLC to stdout. A rejected input exits nonzero and preserves any existing output file. Run the differential tests and source proof from the same environment.

```sh
alr -n exec -- scripts/m1-check
```

The default Ada backend parses the source, resolves names and builds typed intermediate code. Before emitting UPLC it validates operand types, expression order and the scope of each local initializer. The original Python compiler remains available for comparison using `--backend python` on either `scripts/spark-cardano` or `scripts/m1-check`.

## M1 source and target profiles

Supply one standalone function body without a separate specification. Single-file compilation uses the GNAT filename, such as `increment.adb` for `Increment`. Project builds use the unit name declared by the GPR naming rules. Use printable ASCII, tabs and ordinary line endings. GNAT checks Ada legality before the project-owned frontend checks subset membership.

| Construct | Supported form |
| --- | --- |
| Types and parameters | Predefined `Integer` and `Boolean`. Parameters use mode `in`, which may be implicit. The body may declare `with SPARK_Mode`. |
| Values and bindings | Decimal integer and Boolean literals, parameter references, and named local constants initialized in declaration order. |
| Expressions | Unary signs, addition, subtraction, multiplication, integer comparisons, Boolean equality and inequality, `not`, `and then`, `or else`, and parentheses. |
| Control flow | A single `return`, or an `if … then … else … end if` whose branches each return. Branches may contain nested returning conditionals. |

The Ada parser accepts up to 256 nested parenthesized expressions and returning conditionals in total along a single parse path. Left-associative arithmetic chains are parsed and emitted iteratively.

The source profile uses signed 32-bit `Integer` and `Integer'Base`, Ada 2022, and strict overflow checking (`-gnato11`). An evaluated dynamic arithmetic operation checks its own result, including an intermediate whose final expression would fit. The frontend rejects static integer intermediates outside this range. Untaken branches and skipped Boolean operands remain unevaluated.

The compiler emits UPLC 1.0.0 using `addInteger`, `subtractInteger`, `multiplyInteger`, `equalsInteger`, `lessThanInteger`, `lessThanEqualsInteger`, `ifThenElse`, and `trace`. Apply arguments in declaration order using the declared types and integer range. On overflow the term traces `spark-cardano:integer-overflow` and evaluates an explicit UPLC error. The CLI exposes this marker with `--trace-mode Logs`. Textual CEK evaluation is the M1 endpoint. Ledger calling conventions, serialization and execution budgets are outside this profile.

## Arbitrary-precision ledger integers

Use Ada 2022's `Big_Integer` for values such as 3,000,000,000 lovelace or a deadline of 1,800,000,000,000 POSIX milliseconds. Import `Ada.Numerics.Big_Numbers.Big_Integers`. The default Ada backend accepts this type for parameters, constants, function results, and decimal literals. The Python prototype implements the earlier M1 scalar profile. [Ada 2022 big integers](https://ada-rapporteur-group.github.io/ARM/Ada_2022/RM-A-5-6.html)

```ada
with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;

--------------------
-- Ledger_Matches --
--------------------
function Ledger_Matches (Datum, Redeemer : Big_Integer) return Boolean
  with SPARK_Mode
is
begin
   return Datum = Redeemer;
end Ledger_Matches;
```

Ledger integers support unary signs, addition, subtraction, multiplication, six comparisons, division (`/`), and remainder (`rem`). Division truncates toward zero and a nonzero remainder has the dividend's sign. For example, `(-7) / 3` is `-2`, and `(-7) rem 3` is `-1` in a `Big_Integer` expression. An evaluated division or remainder by zero fails. A skipped branch or short-circuit operand incurs no such failure. Execution still consumes the ledger's CPU and memory budgets.

Use Ada's qualified expression syntax, such as `Big_Integer'(3_000_000_000)`, to give a literal an explicit ledger-integer type where its context does not supply one. [Deadline and amount example](tests/ledger-integers/fixtures/ledger_due.adb)

Use `To_Big_Integer (Small)` to widen a signed 32-bit `Integer`. Use `To_Integer (Wide)` to narrow a ledger integer. Generated UPLC checks the signed 32-bit bounds before returning a narrowed value. When running the same source natively, the standard library's narrowing guarantee depends on its precondition being enabled. The regression harness builds the installed GNAT big-integer package in a temporary directory with contract checks enabled.

```sh
alr -n exec -- scripts/ledger-integer-check
alr -n exec -- spc build tests/m2/contracts.gpr --entry Ledger_Matches \
  --target plutus-v3-spending -o ledger_matches.plutus
```

## Compile a Plutus V3 spending validator

The `plutus-v3-spending` target takes a datum, a redeemer, and an optional third parameter of type `Cardano.Contexts.Spending_Context`. The function returns `Boolean`. The datum can be an `Integer`, `Big_Integer`, byte string, or supported record. The redeemer can be an `Integer`, `Big_Integer`, byte string, or enumeration. The included `Datum_Matches` function accepts a spend when the two signed 32-bit integers are equal. [Example source](tests/m2/fixtures/datum_matches.adb)

**Use only test funds with these examples.** Neither `Datum_Matches` nor `Within_Budget` checks who signed the transaction or where the funds go. Anyone can match a public inline integer datum, and the spender chooses the unit price in `Within_Budget`. Both rules can be satisfied without the original wallet owner's signature.

Run the build from the compiler checkout with the Alire environment configured and the pinned `uplc` binary on `PATH`.

```sh
alr -n exec -- spc build tests/m2/contracts.gpr --entry Datum_Matches \
  --target plutus-v3-spending -o validator.plutus
```

Use `--entry Within_Budget` with the same project to compile a spending validator that reads quantity from the datum and unit price from the redeemer. It accepts nonnegative values whose signed 32-bit product is at most 100. Quantity 4 and unit price 25 pass. A unit price of 26 exceeds the limit, and multiplying 65,536 by itself raises overflow and rejects the spend. [Example source](tests/m2/fixtures/within_budget.adb)

The compiler emits UPLC 1.1.0. The script checks the spending purpose, requires a present datum matching its declared type, and decodes the redeemer according to its Ada type. Every parameter or component declared as `Integer` must fit in the signed 32-bit range. A true result returns unit. A false result or failed check raises a script error. Two-parameter predicates read the datum and redeemer. A third spending-context formal enables the transaction queries below. The pinned Plutus tool serializes the program, and the launcher writes the bytes as `cborHex` in a `PlutusScriptV3` text envelope. [V3 context definition](https://github.com/IntersectMBO/plutus/blob/889179340895f53f3fbf00502d220fedfbb5b737/plutus-ledger-api/src/PlutusLedgerApi/V3/Contexts.hs)

### Record datums

Define the datum in an ordinary package specification. For example, payment terms are a record with two `Big_Integer` fields. Import the package in a standalone function, declare the first parameter using the record type, and read components with Ada's `Datum.Field_Name` syntax. A direct source build looks for the specification next to the function under its GNAT filename. A project build uses the package specification and naming rules selected by the GPR project. [Example package](tests/m2/fixtures/payment_types.ads) · [Payment predicate](tests/m2/fixtures/payment_matches.adb)

```sh
alr -n exec -- spc build tests/m2/contracts.gpr --entry Payment_Matches \
  --target plutus-v3-spending -o payment_matches.plutus
```

Encode this payment datum as Plutus Data constructor `0` with exactly one integer per field in Ada declaration order. Field names are part of the source interface. The serialized data carries the positions. This example represents `Amount_Lovelace = 3_000_000_000` and `Deadline_Ms = 1_800_000_000_000`.

```json
{"constructor": 0, "fields": [{"int": 3000000000}, {"int": 1800000000000}]}
```

`Payment_Matches` accepts a redeemer equal to the declared amount when the stored deadline is at least `1800000000000`. The predicate reads these declared values only. It does not authenticate the spender, enforce a payout, or read network time. The decoder checks the tag, field count, integer kinds and declared ranges even for fields the predicate ignores. With the textual UPLC target, pass the entire constructor as one `data` argument, followed by the scalar arguments.

### Typed redeemers and case expressions

Declare a named action in a package specification. Each identifier in the enumeration maps to a Plutus Data integer in declaration order, starting at zero. For `type Escrow_Action is (Release, Refund);`, encode `Release` as `{"int": 0}` and `Refund` as `{"int": 1}`. The decoder rejects out-of-range integers and other Data kinds, including constructors tagged 0 or 1. Reordering or inserting literals changes the on-chain meaning of existing ordinals. [Action declaration](tests/m2/fixtures/escrow_types.ads)

```ada
return (case Action is
           when Escrow_Types.Refund  => Datum = 9,
           when Escrow_Types.Release => Datum = 7);
```

The selector can be an enumeration or Boolean value, including a record discriminant. Each possible action must have one matching alternative. Group names with `|` or use a final `when others` for the remaining values. Only the selected expression is evaluated. The package can declare one enumeration with identifier literals alongside its byte and record types. If a package makes an enumeration literal named `True` or `False` visible with `use`, qualify it in expressions (for example, `Actions.True` or `Standard.True`). For raw UPLC, pass the action position as an integer constant. [Example predicate](tests/m2/fixtures/action_matches.adb)

```sh
alr -n exec -- spc build tests/m2/contracts.gpr --entry Action_Matches \
  --target plutus-v3-spending -o action_matches.plutus
```

`Action_Matches` demonstrates dispatch. Anyone can release a datum of 7 or refund a datum of 9. The example checks only the action and datum. An escrow also needs to enforce the signer, recipient, payout amount and deadline.

### Byte strings, optional values and discriminated records

Use an Ada array of `Interfaces.Unsigned_8` for Plutus byte strings. A fixed-length subtype is useful for values such as Cardano payment key hashes. The generated script checks the byte-string kind and the declared length, including for unused inputs. Supported byte operations are equality, inequality and `'Length`. Scalar byte arguments take UPLC byte-string constants on the raw target and Plutus Data bytes at the spending boundary.

```ada
type Bytes is array (Positive range <>) of Interfaces.Unsigned_8;
subtype Key_Hash is Bytes (1 .. 28);
```

A plain record uses constructor 0, with one field per component in declaration order. A discriminated record uses the position of its Boolean or enumeration discriminant as its constructor tag. Its common fields precede the fields of the selected alternative. The decoder checks the exact field count, kinds and bounds of every active component, even unused ones. Selecting an inactive component fails if the expression is evaluated. Boolean-discriminated records can express an optional value. [Schema and wire order](tests/m2/fixtures/escrow_data_types.ads)

| Ada value in the escrow example | Plutus Data |
| --- | --- |
| Optional amount absent | Constructor 0, no fields |
| Optional amount present | Constructor 1, one integer field |
| Release terms | Constructor 0, one optional amount field |
| Refund terms | Constructor 1, no fields |

The example datum contains a buyer hash, seller hash, stored deadline and terms. The predicate checks distinct hashes, a positive stored deadline, matching action and terms, and a positive minimum for release. It reads only the datum and redeemer. Actual escrow authorization also requires transaction signer, payout and validity-interval checks. [Example validator](tests/m2/fixtures/escrow_data_matches.adb)

```sh
alr -n exec -- spc build tests/m2/contracts.gpr --entry Escrow_Data_Matches \
  --target plutus-v3-spending -o escrow_data_matches.plutus
```

The profile supports one byte-array type per schema and fixed subtypes with static bounds `1 .. N`. Unconstrained byte arrays can be scalar parameters. Byte fields in records require a fixed length. Declare nested record types before their enclosing types. The frontend limits expanded composite layouts to 1,024 nodes and 32 record levels.

### Export a CIP-57 contract blueprint

An off-chain transaction builder can read the script and its datum and redeemer schemas from one `plutus.json` file. Select spending, minting, withdrawal, certificate, voting, proposal, or multi-purpose entries from a GPR project, or pass a standalone `.adb` file. The Ada backend and the pinned UPLC serializer are required. Omitting `-o` writes the blueprint to stdout. [CIP-57 specification](https://cips.cardano.org/cip/CIP-0057)

```sh
alr -n exec -- spc build examples/escrow/escrow.gpr --entry Escrow \
  --target cip57 --contract-version 1.0.0 -o plutus.json
```

`validators[0]` describes `escrow.spend`. Resolve each argument’s `schema.$ref` against `definitions` using JSON Pointer. The escrow datum is constructor 0 with the buyer’s 28-byte hash, the seller’s 28-byte hash, and an arbitrary-precision deadline, in that order. The redeemer schema maps `release` and `refund` to integer ordinals 0 and 1. The ledger supplies the spending context separately. The preamble’s contract version defaults to `0.0.0` for unversioned projects.

`compiledCode` is the same hex string emitted as `cborHex` by `--target plutus-v3-spending`. `hash` is the Cardano script hash for those Plutus V3 bytes. To export a Cardano CLI text envelope from an existing blueprint with Aiken, run `aiken blueprint convert . > escrow.plutus` in the directory containing `plutus.json`. The schemas describe admissible wire shapes. The compiled validator enforces the transaction’s signer, payout and time conditions.

`Cardano.Data.Value` arguments reference the unconstrained `Data` definition (`{}`). The validator determines which data it accepts. An entry using `Cardano.Transactions.Transaction_Context` gets the multi-purpose `.else` blueprint title. The project includes both forms in `Inspect_Assets` and `Inspect_Transaction`.

Export the escrow and token validators from the example project with one command. The compiler orders entries by Ada unit name and writes the output after every entry succeeds.

```sh
alr -n exec -- spc build examples/contracts.gpr --entry Escrow --entry Issued_Token \
  --target cip57 --contract-version 1.0.0 -o plutus.json
```

An issued-token template takes two byte strings, the issuer's 28-byte verification key hash and an asset name of up to 32 bytes. The blueprint lists the unapplied formals in declaration order. At deployment, use a tool such as Aiken to apply CBOR-encoded Plutus Data, or pass hexadecimal byte payloads to the compiler. These two commands use the same application convention and emit the same executable bytes.

```sh
alr -n exec -- spc build examples/contracts.gpr --entry Issued_Token --target cip57 \
  --param-data-bytes "$ISSUER_KEY_HASH" --param-data-bytes 535043 -o applied.json
alr -n exec -- spc build examples/contracts.gpr --entry Issued_Token --target plutus-v3-minting \
  --param-data-bytes "$ISSUER_KEY_HASH" --param-data-bytes 535043 -o issued.plutus
```

The `hash` in each blueprint identifies precisely the code in that document. Applying a parameter changes the code and hash. Deploy after all parameters have been applied. The original `--param-bytes` target embeds constants directly in the wrapper and reproduces existing M6 policies. Keep the original parameter convention when rebuilding an existing policy ID.

The `Approve_Withdrawal`, `Approve_Certificate`, `Approve_Vote`, `Approve_Proposal` and `Approve_Multiple` entries use the same parameter and project export commands. A single multi-purpose policy can serve each of the six Conway script purposes. For `.vote`, `.propose` and `.else` (multi-purpose), the blueprint identifies the handler in its title and omits the optional argument-level `purpose` because the pinned CIP-57 schema enumerates only `spend`, `mint`, `withdraw` and `publish`. [CIP-57 argument schema](https://github.com/cardano-foundation/CIPs/blob/2536aeb5097b033e8cdb06e16b5b2939cf20839b/CIP-0057/schemas/plutus-blueprint-argument.json)

### Deploy a policy with a record and an integer

A redeemer-only policy can take one record as its first formal, followed by
scalar deployment arguments, the redeemer and the context. The
[test policy](tests/m6/configured_policy.adb) accepts actions inside an inclusive
range except for one excluded action. It has no authorization check and is for
testing only. These commands export its template and specialize it to accept
−2, −1, 1, 2, 3 and 4.

```sh
alr -n exec -- spc tests/m6/configured_policy.adb --target cip57 -o template.json
alr -n exec -- spc tests/m6/configured_policy.adb --target plutus-v3-minting \
  --param-record '{"minimum":-2,"maximum":4}' --param-integer 0 -o configured.plutus
```

Use `--target cip57` with just the record to leave the integer open for later
application. A script envelope requires all arguments in declaration order.
`--param-integer` accepts signed decimal values. Ada `Integer` uses the range
−2³¹ through 2³¹−1. Use `Big_Integer` for larger values.

Use the exact lowercase field names from the blueprint in `--param-record`.
The compiler encodes fields in declaration order and rejects missing, extra
or duplicate fields. Use JSON objects for nested records and hexadecimal strings
for fixed-length byte fields. For a variant, include
`"$constructor"` with the numeric constructor index and supply only the
fields active for that constructor. Ordinary records use constructor 0.
On-chain decoding checks the supplied Data even when another tool applies it.

Run `alr -n exec -- python3 tests/m6/deployment_check.py` to check the template,
partial application, serialized policy and rejection cases.

### Navigate, format, test and document the project

Open `examples/` as the editor workspace with the Ada language server. Its `.als.json` selects `contracts.gpr`, so Go to Definition on `Cardano.Contexts.Signed_By` in `issued_token.adb` reaches the shared ledger API. Format Document uses Ada formatting on the active buffer. CI checks both operations against Ada Language Server 2026.3.202607051. Compiler diagnostics identify the physical source file, line and column selected by GPR. [Ada Language Server settings](https://github.com/AdaCore/ada_language_server/blob/2026.3.202607051/doc/settings.md)

With GNATdoc 26.0.0 on the path, generate the project's HTML reference from the repository root. The output includes the escrow, minting policy and imported ledger types. Install the tool from the pinned Alire index with `alr -n install --prefix=/absolute/path/to/doc-tools gnatdoc=26.0.0` and add that prefix's `bin` to the path. [GNATdoc guide](https://docs.adacore.com/live/wave/gnatdoc4/html/gnatdoc-doc/introduction.html)

```sh
alr -n exec -- gnatdoc -P examples/contracts.gpr --generate=body -O obj/contract-docs
```

Use `spc test` and `spc bench` to check and measure a validator in any of the six Conway script purposes. A multi-purpose suite can run one compiled script across all six. Generated failures shrink to a replayable case in the same role. [Ledger testing and benchmarks](docs/ledger-testing.md)

### Pure package helpers

Declare pure expression functions in the imported package specification, after any types and helpers they use. A helper can take positional scalar arguments and return an `Integer`, `Big_Integer`, `Boolean`, byte string, or the package’s enumeration. Fixed-length byte subtypes are checked on entry and return. Pass individual components when calling a helper with values from a record. Its expression can call earlier helpers in the same package. The compiler checks argument and result types and rejects recursion. Each argument is evaluated once when the call executes, including unused arguments. Calls in untaken branches and skipped short-circuit operands stay unevaluated. The emitted script includes only helpers reachable from the entry and its evaluated local declarations.

```ada
function Is_Positive (X : Big_Integer) return Boolean is (X > 0);
```

### Build an escrow that checks the transaction

The native Ada escrow stores the buyer and seller payment key hashes and a positive POSIX deadline in its datum. The buyer must authorize either action. Release pays the seller before the deadline. Refund pays the buyer at or after it. Build the serialized validator from the repository root. [Ada policy](examples/escrow/escrow.adb) · [Datum and action types](examples/escrow/escrow_types.ads)

```sh
alr -n exec -- spc build examples/escrow/escrow.gpr --entry Escrow \
  --target plutus-v3-spending -o escrow.plutus
```

Import `library/cardano_contracts.gpr` in the contract project and `with Cardano.Contexts;` in the entry. Use its qualified queries with the third formal. The spending wrapper supplies the ledger's own context. The datum and redeemer retain their existing wire format. In this example the datum is constructor 0 with two 28-byte strings followed by an integer. Release and Refund have integer redeemers 0 and 1. [Library interface](library/cardano-contexts.ads)

With the pinned GNATprove, UPLC and Cardano CLI tools on `PATH`, generate a proof receipt for the serialized escrow. It records both source settlement contracts and independent checks of buyer authorization, full-value payout, input isolation and deadline handling on the compiled UPLC. The receipt identifies the Cardano script hash. [Assumptions and proof coverage](docs/escrow-assurance.md)

```sh
alr -n exec -- sh -c 'scripts/prove-escrow --negative-controls > escrow-assurance.json'
```

| Query | What it checks |
| --- | --- |
| `Signed_By (Ctx, Key)` | The 28-byte hash appears in the required signers of the transaction body. Cardano verifies the corresponding key witness. A wallet building the spend must both list the buyer and obtain the buyer's signature. |
| `Before_Deadline (Ctx, Time)` | The upper validity bound is finite and earlier than `Time`, or equals `Time` with an exclusive endpoint. |
| `At_Or_After (Ctx, Time)` | The lower validity bound is finite and greater than or equal to `Time`. Both time queries use POSIX milliseconds. |
| `Pays_Own_Value_To (Ctx, Key)` | Exactly one ordinary script input matches the spending reference. Every other ordinary input is key-controlled. One output pays its complete lovelace and native-token value to the designated enterprise key address. A split, short, or excess payout fails. |

The spending reference identifies the deposit even when its input is later in transaction order. Requiring a single script input prevents two deposits from sharing one payout. Reference inputs are outside that check. The fee can come from a separate key input. The native `Cardano.Contexts.Model` package supplies typed inputs, outputs, assets and time bounds for Ada tests. The raw UPLC target takes a Plutus Data context as the third argument for differential execution.

To run the local ledger checks, install the pinned Cardano CLI and protocol fixtures into the tool directory from setup. The tests evaluate synthetic Conway transactions offline under protocol 10.0.

```sh
sh scripts/m2-setup-oracle "$m0_tools/m2-bin"
export PATH="$m0_tools/m2-bin:$PATH"
alr -n exec -- scripts/m2-check
alr -n exec -- python3 tests/m2/payment_record_check.py
alr -n exec -- python3 tests/m2/action_check.py
alr -n exec -- python3 tests/m2/escrow_data_check.py
alr -n exec -- python3 tests/m2/composite_profile_check.py
alr -n exec -- python3 tests/m2/helper_check.py
alr -n exec -- python3 tests/m2/context_frontend_check.py
alr -n exec -- python3 tests/m5/context_check.py
alr -n exec -- python3 tests/m5/wire_context_check.py
alr -n exec -- python3 tests/m5/escrow_ledger.py
alr -n exec -- python3 tests/m6/mint_context_check.py
alr -n exec -- python3 tests/m6/mint_ledger.py
```

## Compile a Plutus V3 minting policy

The `Issued_Token` example lets an issuer mint one token with redeemer `0` or burn one with redeemer `1`. Each transaction must list the issuer as a required signer and carry the issuer’s signature. The policy ID commits to the issuer’s public payment key hash and the asset name supplied at build time. Changing either parameter produces a different policy ID. [Ada policy](examples/minting/issued_token.adb)

```sh
issuer_hash=$(cardano-cli address key-hash --payment-verification-key-file issuer.vkey)
alr -n exec -- spc build examples/minting/minting.gpr --entry Issued_Token \
  --target plutus-v3-minting --param-bytes "$issuer_hash" --param-bytes 535043 \
  -o issued_token.plutus
cardano-cli hash script --script-file issued_token.plutus
```

Supply `--param-bytes` once for each leading byte-string formal in declaration order. Each takes 0–32 hexadecimal-encoded bytes, with exactly 28 bytes for `Cardano.Contexts.Key_Hash`. Here `535043` encodes the asset name `SPC`. The remaining formals are an integer or enumeration redeemer and a final `Cardano.Contexts.Minting_Context`. A minting policy returns `Boolean`. On-chain, Cardano supplies its single script-context argument with the redeemer and executing policy ID.

`Cardano.Contexts.Mints_Exactly (Ctx, Name, Quantity)` checks that the executing policy’s mint entry contains exactly one asset with the supplied name and signed nonzero quantity. Other policies can mint or burn in the same transaction. The example limits each authorized operation to one unit. The issuer can sign further transactions, so the example has no lifetime supply cap. [Ledger queries](library/cardano-contexts.ads)

### Mint once using a seed output

`One_Shot` permits one unit of the configured asset name when redeemer `0` accompanies an ordinary input spending the designated seed UTxO. The seed is a `Cardano.Transactions.Output_Reference` containing a 32-byte transaction ID and a zero-based output index from 0 through 65,535. If the seed is output `#0`, spending its sibling `#1` or listing `#0` as a read-only reference input fails. Cardano permits the seed to be spent once. Whoever can spend it controls issuance, and spending it without minting forfeits that opportunity. This example rejects burns. [Ada policy](examples/minting/one_shot.adb) · [Typed input query](library/cardano-transactions.ads)

Export the reusable template or build a script for one deployment. Replace the illustrative seed with an unspent output you control. The asset name `535043` encodes `SPC`.

```sh
seed='0101010101010101010101010101010101010101010101010101010101010101#0'
alr -n exec -- spc build examples/minting/minting.gpr --entry One_Shot \
  --target cip57 -o plutus.json
alr -n exec -- spc build examples/minting/minting.gpr --entry One_Shot \
  --target plutus-v3-minting --param-output-reference "$seed" \
  --param-data-bytes 535043 -o one_shot.plutus
cardano-cli hash script --script-file one_shot.plutus
```

For an independent blueprint consumer, apply the seed as Plutus Data constructor 0 with two fields, the transaction ID bytes and the output index integer. Then apply the asset name as a byte string. Changing either parameter changes the policy ID.

## Compile another Conway script purpose

A typed entry takes deployment byte parameters, an integer or enumeration redeemer, and its final opaque context. All four examples require the issuer in the transaction's required signers. Cardano separately verifies its signature. From the project root use the issuer's 28-byte verification key hash.

```sh
alr -n exec -- spc build examples/purposes/purposes.gpr --entry Approve_Withdrawal \
  --target plutus-v3-rewarding --param-bytes "$ISSUER_HASH" -o withdrawal.plutus
```

| Target | Example | What the example approves |
| --- | --- | --- |
| `plutus-v3-rewarding` | `Approve_Withdrawal` | A zero reward withdrawal for the executing script credential. |
| `plutus-v3-certifying` | `Approve_Certificate` | A stake deregistration certificate. |
| `plutus-v3-voting` | `Approve_Vote` | A vote by a script DRep. |
| `plutus-v3-proposing` | `Approve_Proposal` | A protocol parameter change carrying this guardrail script. |
| `plutus-v3-multi` | `Approve_Multiple` | The redeemer equals the executing purpose's V3 ordinal. One deployed script and hash can serve all six purposes. |

The specialized policies require integer redeemer 0. The multi-purpose example uses 0 for mint, 1 for spend, 2 for withdrawal, 3 for certificate, 4 for vote and 5 for proposal. Its spending invocation permits an absent datum. Use the spending target to decode typed datums. Consult the V3 constructors for the ordinals accepted by `Certificate_Is`, `Voter_Is` and `Proposal_Is`. The ledger supplies the trusted ScriptInfo and TxInfo; nested fields unused by these queries are opaque. These examples demonstrate authorization and constructor selection. They do not implement a constitution's financial or voting policy. [Plutus V3 contexts](https://plutus.cardano.intersectmbo.org/haddock/latest/plutus-ledger-api/PlutusLedgerApi-V3-Contexts.html)

Run the native and serialized boundary tests and the offline ledger evaluations with the pinned CLI and protocol fixtures on the path.

```sh
alr -n exec -- python3 tests/m6/purpose_wire.py
alr -n exec -- python3 tests/m6/purpose_ledger.py
```

## Read a resolved transaction input

`Cardano.Transactions.Input_At (Ctx, Ref)` looks up an ordinary input by its transaction ID and output index. Use it in a spending validator or minting policy. A spending validator can get the reference of the output it is spending from `Own_Reference (Ctx)`. Binding the result to a local constant lets several field selections share the lookup.

```ada
Input : constant Cardano.Transactions.Transaction_Input :=
  Cardano.Transactions.Input_At (Ctx, Cardano.Transactions.Own_Reference (Ctx));
```

`Input.Reference` identifies the spent output. `Input.Resolved.Lovelace` gives its ADA amount as an arbitrary-precision integer. `Input.Resolved.Address.Is_Script` distinguishes script and payment-key credentials, and `Payment_Hash` holds the 28-byte hash of that credential. Use `Asset_Quantity` on the resolved output to look up a native token. A missing or duplicate selected reference fails script execution and raises `Constraint_Error` in native Ada. Read-only reference inputs and collateral do not qualify. [Typed transaction API](library/cardano-transactions.ads)

### Inspect a staking reference

The same fields are available on `Input.Resolved.Address` and `Output.Address`.

| Reference | Has_Stake_Reference | Has_Stake_Credential | Stake_Is_Pointer | Stake_Is_Script |
| --- | --- | --- | --- | --- |
| Enterprise | False | False | False | unavailable |
| Key | True | True | False | False |
| Script | True | True | False | True |
| Pointer | True | False | True | unavailable |

Guard the 28-byte hash and script flag with short-circuit evaluation.

```ada
return Address.Has_Stake_Credential
  and then not Address.Stake_Is_Script
  and then Address.Stake_Hash = Expected_Key;
```

Reading either credential field on an enterprise or pointer address raises
`Constraint_Error` in native Ada and fails script evaluation. A reference alone
does not establish delegation or authorize spending. The [test predicate](tests/m6/stake_matches.adb)
illustrates the four cases. Guard `Stake_Slot`, `Stake_Transaction_Index` and
`Stake_Certificate_Index` with `Stake_Is_Pointer`. These nonnegative big integers
identify the slot, transaction and certificate. Reading them on another address
raises `Constraint_Error` in Ada and fails script evaluation.

In native models, replace the old `Enterprise` Boolean in `Model.Address`
aggregates with `No_Stake`, `(Stake_Key, Hash)`, `(Stake_Script, Hash)` or
`(Stake_Pointer, Slot, Transaction, Certificate)` from `Cardano.Contexts.Model`.
Native callers building a `Payment_Address` directly must supply its new discriminant
and corresponding fields.

The `Minimum_Input` example accepts datum and redeemer `0` when its own script output contains at least 5,000,000 lovelace. Exactly 5 ADA passes. At 4,999,999 lovelace, even spending a 9 ADA sibling from the same transaction fails. Anyone can spend a qualifying output, and an underfunded output sent to this example stays locked. [Validator source](examples/transaction/minimum_input.adb)

```sh
alr -n exec -- spc build examples/transaction/transaction.gpr --entry Minimum_Input \
  --target plutus-v3-spending -o minimum_input.plutus
```

## Check a payout at a specific output index

`Cardano.Transactions.Output_At (Ctx, Index)` selects one of the new outputs created by a spending or minting transaction. Index zero selects its first output. A negative index or an index beyond the last output fails script execution and raises `Constraint_Error` in native Ada. The result exposes the same payment credential and lovelace fields as a resolved input.

The `Minimum_Payout` example takes a 28-byte payment key hash as its inline datum and an integer output index as its redeemer. If the redeemer is `1`, the **second** output must pay that key at least 5 ADA. A 9 ADA payment in the first output cannot make up a one-lovelace shortfall in the second. A script credential with the same hash also fails. [Validator source](examples/transaction/minimum_payout.adb)

Anyone may submit a qualifying transaction. The rule checks one minimum payout. It permits the spender to direct the remaining funds and allows multiple script inputs to share a qualifying payout. A datum containing an invalid key hash can leave funds locked.

```sh
alr -n exec -- spc build examples/transaction/transaction.gpr --entry Minimum_Payout \
  --target plutus-v3-spending -o minimum_payout.plutus
```

## Check a native token payout

`Cardano.Transactions.Asset_Quantity (Output, Policy, Name)` returns the number of units of a native token in one output. Pass an output from `Output_At` or the `Resolved` field of an ordinary input from `Input_At`. The policy ID is 28 bytes, and the asset name is a sequence of zero to 32 bytes. The result is an arbitrary-precision integer. An absent policy or name yields zero. A duplicate match or a malformed selected quantity fails validation. Use the existing `Lovelace` field to read ADA.

`Ticket_Payout` takes a datum whose fields are the recipient’s payment key hash, the ticket policy ID and a six-byte asset name such as `TICKET`, in that order. Its integer redeemer selects a new output by zero-based index. That output must pay the recipient at least 5 ADA and exactly one unit of that asset. If the genuine ticket is in another output and the selected output carries a same-name token under a different policy, the spend fails. [Validator](examples/transaction/ticket_payout.adb) · [Datum](examples/transaction/ticket_terms.ads)

The example checks delivery. The depositor chooses the asset in the datum, anyone may submit a qualifying spend, and multiple script inputs can share one qualifying payout. The minting policy determines who can issue tickets and how many can exist.

```sh
alr -n exec -- spc build examples/transaction/transaction.gpr --entry Ticket_Payout \
  --target plutus-v3-spending -o ticket_payout.plutus
```

Native Ada tests that construct a `Cardano.Transactions.Transaction_Output` aggregate directly can add `others => <>` after the address and lovelace fields to initialize an empty asset collection. To model tokens, populate `Cardano.Contexts.Model.Transaction_Output.Value.Assets` before calling `Output_At` or `Input_At`.

## Read the full Conway transaction

A policy taking `Cardano.Transactions.Transaction_Context` can read all sixteen Plutus V3 `TxInfo` fields. The interface preserves the ledger's constructors, list order, map entries, arbitrary-size integers and byte strings as immutable `Cardano.Data.Value` objects. It also exposes the raw redeemer and executing `Script_Info`. `examples/transaction/inspect_transaction.adb` checks the purpose, an issuer's required signer and the structure of every field. [Transaction projections](library/cardano-transactions.ads) · [Plutus V3 ledger interface](https://plutus.cardano.intersectmbo.org/haddock/latest/plutus-ledger-api/PlutusLedgerApi-V3-Contexts.html)

| Transaction data | Accessors in `Cardano.Transactions` |
| --- | --- |
| UTxOs | `Inputs`, `Reference_Inputs`, `Outputs` |
| Value, time and identity | `Fee`, `Mint`, `Valid_Range`, `Transaction_Id` |
| Stake and governance | `Certificates`, `Withdrawals`, `Votes`, `Proposals`, `Treasury_Amount`, `Treasury_Donation` |
| Script data and signers | `Required_Signers`, `Redeemers`, `Datums` |

The specialized spending interface provides `Before_Deadline` and `At_Or_After` for validity intervals. Use the raw `Valid_Range` projection for other interval logic.

Use `Cardano.Data.Kind` to select a Data variant, `Tag` for its constructor number, and `Count` for the number of fields, elements or pairs. `Element`, `Map_Key` and `Map_Value` take zero-based indices. `Contains` searches a list. `Has_Key` tests for a map key before a required `Lookup`. `Quantity` reads a nested multi-asset map and yields zero for a missing policy or name. Map lookups return the first matching key. Wrong kinds, missing required entries and invalid indices raise a native exception and fail on-chain evaluation. Use short-circuit conditions when a validator accepts untrusted datum or redeemer shapes. [Plutus Data operations](library/cardano-data.ads)

`Empty_List`, `Prepend`, `Empty_Map`, `Prepend_Entry` and `Make_Constructor` build ordered Data. `Bytes_Data` and `Integer_Data` wrap scalar values. `As_Bytes` and `As_Integer` extract them. The `Inspect_Assets` spending example checks an amount in a raw multi-asset datum. It demonstrates collection handling and permits any signer who supplies the matching amount.

### Sum a list of asset quantities

`Cardano.Data.Sum_Integers (Datum)` adds a list of signed Plutus integers and returns a `Big_Integer`. The empty list sums to zero. An integer redeemer of 7 therefore spends an output with datum `[12, -8, 3]`. Anyone who knows the sum can spend this example. It imposes no signature or payout requirement. [Ada validator](examples/collections/sum_quantities.adb)

```sh
spc build examples/collections/collections.gpr --entry Sum_Quantities --target plutus-v3-spending -o sum_quantities.plutus
```

The fold consumes one list element per step and terminates at the empty tail. A non-list datum or any non-integer element fails validation. The compiler imposes no item-count limit. The transaction size and execution budget bound what fits on-chain, and integer size also affects the cost of addition.

### Search a list of Plutus Data

`Cardano.Data.Find (Items, Key, Rules.Matches'Access)` returns the first matching item in list order. A missing match raises `Constraint_Error` in Ada and fails evaluation on-chain. `Cardano.Data.Exactly_One` takes the same arguments and returns a Boolean. It stops at the second match. Neither operation visits a skipped suffix. Both require a Data list and a package expression function taking the item and key as `Cardano.Data.Value` and returning `Boolean`.

Use `Cardano.Data.Field (Item, 0)` to read the first field when the item must be a constructor. `Element` accepts either a list or a constructor. Both use zero-based indices and fail on a missing field.

### Supply a combining function

Use `Cardano.Data.Fold_Integers (Items, Initial, Quantity_Rules.Combine'Access)` to choose the initial value and how each item updates it. Declare the combining rule as a package expression function taking two ledger integers and returning a ledger integer. The compiler resolves the function during the build. An empty list returns the initial value without calling the function. The fold decodes every item in list order, including when the rule ignores that item.

For numeric iteration, `Cardano.Data.Fold_Range (First, Last, Initial, Combine'Access)` calls the step once for each ledger integer from `First` through `Last` in ascending order. When `First > Last`, the result is `Initial`. The loop takes a number of steps proportional to the interval length. Each step also incurs the author's combining-function cost. The [range validator](examples/collections/score_range.adb) checks the span before the fold and accepts at most 64 iterations. Its reference policy starts at two and updates the score with `3 * Score + Index`. The interval from −1 through 1 therefore requires 46. Anyone who knows the score can spend this example. Strict endpoint and seed evaluation also applies to empty intervals.

A returning `case` statement can match a discriminant and then use a nested `case` in the selected branch. Every arm must return. The [pending-change example](examples/transitions/claim_change.adb) selects an active outer state, checks whether its nested change is present, and reads the positive quantity from that branch. The decoder validates constructor tags and field counts before the policy runs.

To reuse one policy with different compile-time parameters, declare an Ada generic package with one or more `Big_Integer` formal objects. Instantiate it in a library package specification with positional signed decimal literals. `spc build` resolves the instance and its template with the project's GNAT naming rules, checks both snapshots with GNAT, and specializes the package helpers. The [range instance](examples/collections/range_rules.ads) passes weight 3 and seed 2 to the [weighted template](examples/collections/weighted_ranges.ads). This profile supports a single direct instance per entry. Generic type and subprogram formals, nested instances, named associations and computed actuals are outside this profile.

The `Order_Quantities` spending example starts at 2 and applies `Accumulator * 3 + Item`. For `[1, 2, -3]`, the successive values are 7, 23, and 66. Reversing the list yields 34. Anyone who supplies the correct result can spend the example output. [Ada validator](examples/collections/order_quantities.adb) · [Combining rule](examples/collections/quantity_rules.ads)

```sh
scripts/spc build examples/transaction/transaction.gpr --entry Inspect_Transaction \
  --target plutus-v3-multi --param-bytes "$issuer_hash" -o transaction.plutus
scripts/spc build examples/transaction/transaction.gpr --entry Inspect_Assets \
  --target plutus-v3-spending -o assets.plutus
alr -n exec -- python3 tests/m6/data_check.py
```

## Preserve state in a continuing output

`examples/counter/counter.gpr` builds `Advance_Counter` for `plutus-v3-spending`. Lock an inline integer 0 at its enterprise script address. To advance, supply the next integer as the redeemer. The validator requires exactly one output at the same address, with the entire locked value and that integer as its inline datum. It rejects a second ordinary script input, a missing native token, and a second continuation. States 1 and 2 advance the same way. At state 3, redeemer 0 allows anyone to close the counter. This example is a public state machine.

## Use hashes and detached signatures

`Cardano.Crypto` exposes `SHA2_256`, `Blake2b_224`, `Blake2b_256` and `Verify_Ed25519` on `Cardano.Contexts.Bytes`. These lower to the corresponding Plutus builtins. A malformed key or signature length yields False. In `examples/crypto/crypto.gpr`, `Check_Signature` accepts the public key and 64-byte message from the datum and checks the signature in the redeemer. The signature covers those exact message bytes. For authorization bound to the actual transaction body, use `Cardano.Contexts.Signed_By` with the ledger's required-signer witnesses.

Native Ada execution of these cryptographic operations links libsodium. Install `libsodium-dev` on Ubuntu or `libsodium` via Homebrew on macOS. If the native linker needs a search path on macOS, set `LIBRARY_PATH="$(brew --prefix libsodium)/lib"`. The on-chain compiler uses the bundled Ada specification for its legality check and the ledger builtins at runtime. Test the native and ledger outputs against independent Python hash computations and the published Ed25519 SHA(abc) example. [RFC 8032, section 7.1](https://www.rfc-editor.org/rfc/rfc8032#section-7.1)

```sh
alr -n exec -- python3 tests/m6/counter_ledger.py
alr -n exec -- python3 tests/m6/crypto_ledger.py
```

For native Ada programs, `Cardano.Crypto.Verify_ML_DSA_44 (Key, Message, Signature)` verifies pure ML-DSA-44 with an empty context. Pass a 1,312-byte raw public key and a 2,420-byte detached signature. Layer 1 targets reject this call. The experimental [Hydra targets](docs/hydra.md) compile it for Heads with larger execution budgets. The [M11 measurements and test instructions](docs/post-quantum-readiness.md) describe the current execution budget limit.

With `--protocol-major 11` on a Plutus V3 target, ordinary Ada conditionals,
`not`, `and then` and `or else` use UPLC Boolean `case`. The selected arm
executes after the condition, preserving short-circuit evaluation. The default protocol 10 and textual UPLC 1.0.0 targets retain their earlier lowering.
Protocol 11 also enables direct cases for ledger decoding and list searches,
fixed-index projections, and reuse of the decoded outer context in raw policies.
Select it only for compatible evaluators. For a raw `Transaction_Context` entry
with a redeemer and no deployment parameters, `--target plutus-v3-spending
--protocol-major 11` restricts the wrapper to spending. Use `plutus-v3-multi`
to handle multiple purposes. Raw CIP-57 entries still use the multi-purpose
wrapper. See the [Boolean tests](tests/m6/boolean_case_check.py) and
[ledger decoding tests](tests/m6/ledger_lowering_check.py).

## Compare validator costs

The frozen Conway portfolio pairs SPARK for Cardano and Aiken decisions and execution units. It also measures how escrow costs change as funding inputs, change outputs, native assets and required signers grow. [Portfolio, measurements and rerun commands](docs/benchmarks/README.md)

## Run a signed lock and spend on a local Cardano network

With the compiler and `uplc` on the paths configured above, install the pinned Cardano node 11.2.1 bundle in its own directory. It includes `cardano-testnet` and Cardano CLI 11.7.0.0 for Apple Silicon macOS and x86-64 Linux.

```sh
sh scripts/m2-setup-testnet "$m0_tools/testnet-bin"
PATH="$m0_tools/testnet-bin:$PATH" alr -n exec -- scripts/m2-testnet-check
```

The check starts a private one-node Conway network and signs transactions with a temporary funded wallet. It locks 10 test ada for each scalar and record validator and creates separate Release and Refund locks for `Action_Matches`, `Escrow_Data_Matches` and the native Ada escrow. The escrow tests require the buyer’s witness, enforce the recipient and exact deposit, and exercise separate time windows. The action tests release the datum of 7 and refund the datum of 9. They also check that a wrong action, an out-of-range ordinal and a malformed redeemer leave the script input and collateral intact. The command prints transaction IDs, stops the node, and removes the temporary wallet and ledger files on exit. [Transaction example](tests/m2/testnet/spend.py)
