# Escrow assurance

The native escrow has two independent checks of authorization. GNATprove checks the Ada body against both settlement rules. A separate checker examines the serialized Plutus V3 program and verifies that a spend cannot succeed if the required-signer list omits the buyer. The return values of the ledger queries remain assumptions of the source proof. [Ada policy](../examples/escrow/escrow.adb) · [Proof contract](../tests/m10/escrow.ads) · [Target checker](../tests/m10/target_check.py)

## Reproduce a receipt

Use the pinned toolchain and the CLI setup from the repository README. Run the following command from a clean checkout. It compiles the escrow in a temporary source snapshot, checks its identity against Cardano CLI, and writes JSON to standard output. Supply the script hash obtained from the deployment you want to verify. [Toolchain setup](../README.md#toolchain-setup) · [Proof command](../scripts/prove-escrow)

```sh
alr -n exec -- sh -c 'scripts/prove-escrow --negative-controls \
  --expect-script-hash f49291467f5b7c79cb5816fd08a70069335cbfc07ea770449fcc9570 \
  > escrow-assurance.json'
```

The receipt lists the SHA-256 digests of the selected source, compiler, checker and toolchain setup files. `sourceRevision` identifies the Git commit whose tree matches those listed paths, including executable modes and the CLI symlink. A change to a listed input leaves this field null. Other paths fall outside this comparison.

The receipt also records GNATprove options, tool-reported versions and SHA-256 digests of the named executable files and bundled cvc5. Version strings are self-reported. The digests identify particular binaries for comparison with trusted copies. Binary hashes can differ across platforms. The receipt's scope excludes dynamically loaded libraries, transitive toolchain dependencies and the host operating system.

The Cardano script hash is BLAKE2b-224 of the V3 language byte `03` followed by the ledger-serialized script bytes. The previously tested M5 escrow is 2,146 serialized bytes. Its envelope SHA-256 is `888e6cd9508b4cf66a2387548772226d49386f83aa93ba712717fe85e27f3a23`.

## Claims and assumptions

| Evidence | Scope |
| --- | --- |
| Ada Release contract | For every well-typed datum and spending context, the result equals the conjunction of distinct parties, a positive deadline, buyer authorization, a validity interval before the deadline, and full payout to the seller. |
| Ada Refund contract | The same equivalence holds with a validity interval starting at or after the deadline and full payout to the buyer. |
| UPLC buyer authorization | For Release and Refund, every execution in the target domain rejects if the required signers omit the buyer. This includes an empty list, arbitrarily many other signers, equal or different parties, and every integer deadline. |
| Concrete UPLC execution | The pinned upstream evaluator accepts one valid Release and one valid Refund on the very same serialized artifact. These examples exercise successful paths. |

GNATprove reads the actual `examples/escrow/escrow.adb` and a proof-only declaration from a separate project. The solver treats the four `Cardano.Contexts` queries as pure functions of their arguments. Interpreting the source result as ledger authorization, time validity and full payout assumes these queries faithfully implement their documented ledger meanings. The ledger checks key witnesses corresponding to required signers. [Query interface](../library/cardano-contexts.ads) · [Ledger and wire verification](verification.md#m5-native-ada-escrow)

The independent target checker uses the pinned upstream UPLC decoder on the emitted envelope. Its input family is a V3 spending invocation with a present escrow datum, arbitrary 28-byte buyer and seller hashes, an arbitrary integer deadline, action 0 or 1, and the 16-field transaction information. The required-signer list ranges over all finite lists of 28-byte key hashes that omit the buyer. Every other transaction-information field and the spending reference is opaque. The check permits passing an opaque field through a lambda. Inspecting it makes the check inconclusive.

The checker implements strict application, lexical closures, delay/force, and the specific builtins reached on this path. It explores both truth values whenever an integer or key comparison is undecided. It proves the signer traversal by induction on list length. The empty case and the nonmatching head case must each return false or raise a script error. The induction hypothesis applies only to a strict tail passed to the same lambda with the same captured environment. Unsupported operations, resource bounds in the checker, and a potentially returning unsigned execution all cause a nonzero exit. This check trusts the upstream Flat decoder and the small symbolic evaluator. It assumes the ledger supplies the context and uses the V3 evaluation semantics. Budget exhaustion can only turn a spend into a failure.

## Controls and remaining work

With `--negative-controls`, the command makes two changes in its temporary copy. Removing the buyer-signature guard from the Ada body must cause GNATprove to report a failed settlement contract. Redirecting the compiler's signer projection to the redeemers field must invalidate the target check when the script starts inspecting that opaque field. The original source and escrow envelope are used for the published receipt.

The source proof covers full value and timing at the Ada ledger-query boundary. The independent target proof covers required buyer authorization. Universal properties of the emitted input/output walkers, value comparison, deadline decoder and malformed-data handling still need separate target proofs. The existing differential and ledger suites exercise these paths on concrete inputs. M10 remains open for that work.
