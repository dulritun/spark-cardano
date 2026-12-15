# M13 · Experimental ML-DSA-44 verification in Hydra

Use the [pinned toolchain](../README.md#toolchain-setup) and UPLC 1.73.0.0.
With OpenSSL 3.5.9 and libsodium available, run from the repository root

```sh
mkdir -p build/m13
alr -n exec -- spc tests/m13/authorize.adb --target hydra-release -o build/m13/authorize.plutus
M11_EXPORT=1 alr -n exec -- scripts/m11-check
alr -n exec -- python3 tests/m13/check.py
```

The compiler recognizes `Cardano.Crypto.Verify_ML_DSA_44 (Key, Message, Signature)`
on three explicit Ada targets. An incorrect raw key or signature length
returns False. Valid lengths are 1,312 and 2,420 bytes respectively.
Verification uses pure ML-DSA-44 with an empty context.

* `hydra` emits the standard Plutus V3 spending envelope for a datum,
  redeemer and optional spending context.
* `hydra-uplc` emits a textual 1.1.0 function for differential evaluation.
* `hydra-release` emits a spending envelope with a specific wire format.
  The five byte-array parameters are Ed25519 key, ML-DSA key, message,
  Ed25519 signature and ML-DSA signature in order. The Ada predicate
  determines which signatures are required. Use the [two-signature
  fixture](../tests/m13/authorize.adb) to require both.

## Release format

The inline datum is constructor 0 with two byte strings, the 32-byte
Ed25519 public key and SHA-256 of the raw ML-DSA public key. The redeemer
is a list of three byte strings, the raw ML-DSA public key, ML-DSA signature
and Ed25519 signature. The wrapper checks the key digest and derives the
signed bytes from the actual spending context

```text
0x48513100 || serialiseData(own TxOutRef) || serialiseData(TxInfo.outputs)
```

Changing an output or the consumed reference changes the signed message.
Check the datum before funding. Anyone can create an output with different
keys at the same address. This fixture has no refund path. The message
does not bind a network, Head ID, validity interval or the entire transaction.

## Limits and implementation

Use a disposable Head with 1 trillion CPU steps, 3 billion memory units,
a 10,250-byte transaction limit and zero execution prices for the experiment.
Budget settings are agreed by the peers separately. The compiler cannot
configure them or guarantee the cost of arbitrary inputs. Use a reference
script and measure each spend. Never lock Layer 1 funds with this script.
Ordinary ledger targets reject ML-DSA calls. The envelope itself has no
network lock. Hydra snapshots and settlement retain conventional signatures.

The Ada backend lowers a dedicated typed operation to a closed UPLC term.
The term is a specialized implementation of the SPARK algorithm, independent
of the Aiken baseline. It does not compile arbitrary SPARK array loops.
Regenerate it with `python3 scripts/generate-ml-dsa > compiler/ada/compiler-ml_dsa.ads`.
The generator reads the SHAKE rotation and round constants from the Ada body.
The conformance test checks reproducibility, target isolation and 86 decisions
after serialization. Formal equivalence and sampler termination remain open.
