# Frontend choice for multi-unit Ada

Keep the project-owned Ada frontend for the published validator subset. Use Libadalang’s project-based declaration lookup when extending the compiler to arbitrary imports and overloaded helpers. Its first integration point should be a declaration adapter feeding the existing typed intermediate representation. GNAT continues to check Ada legality. The compiler owns subset checks, lowering and ledger encoding.

## Comparison

At revision `6444e10` we passed the same six entry units and project files to GNAT 16.1.0, the current compiler, and Libadalang 26.0.0. GNAT checked legality. Libadalang loaded each GPR project and looked up the selected source name with imprecise fallback disabled. The compiler built each entry through `spc build`.

| Corpus case | GNAT | Libadalang declaration | SPARK for Cardano at the tested revision |
| --- | --- | --- | --- |
| Field of an imported record | Legal | `payment_types.ads`, amount field | Compiled |
| Imported expression function used by nested escrow data | Legal | `escrow_data_types.ads`, positive-amount helper | Compiled |
| Qualified callback passed to a list fold | Legal | `quantity_rules.ads`, combining function | Compiled |
| Integer overload beside a Boolean overload | Legal | Integer declaration in `choice.ads` | Diagnosed unsupported overload |
| Identically named functions from two imported user packages | Legal | Selected `Other.Adjust` in `other.ads` | Diagnosed the one-user-package restriction |
| Missing function in an imported package | Rejected | Unresolved | Rejected by the GNAT legality check |

The first three cases establish an existing path from legal multi-unit Ada to an emitted script. The next two show where precise declaration identities can extend that path. Before enabling either construct, lower the chosen declaration, compare its output with native Ada and an independent ledger reference, and require ambiguous or unresolved calls to fail. The lookup probe measures declaration resolution only.

## Reproduce the study

From a checkout containing the probe, put the pinned project toolchain on `PATH` and run:

```sh
(cd tests/m7/frontends && alr -n build)
alr -n exec -- python3 tests/m7/frontends/compare.py 6444e100ee289cce9438c07b58fb10a314253ea0
```

The comparison archives the selected compiler commit into a temporary directory. It checks declaration file and line, legality, compilation outcome, and output creation. Its JSON includes the script digests and diagnostics. The probe has a separate Alire manifest for its analysis dependencies.
