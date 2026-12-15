# M11 · Post-quantum readiness

**Status — native verification implemented.** The experimental spending probe exceeds the pinned Conway transaction budget. Layer 1 hybrid escrow remains blocked on a feasible verifier. [M13](hydra.md) adds an experimental Hydra release path.

This milestone covers detached signatures in application logic. Cardano's transaction witnesses and [required signers](../README.md#use-hashes-and-detached-signatures) retain their existing roles. Key generation, signing and key custody are outside this plan.

## M11.1 · Verify ML-DSA-44 in native Ada/SPARK

Follow the argument order of [`Cardano.Crypto.Verify_Ed25519`](../library/cardano-crypto.ads). The native `Cardano.Crypto` declaration uses `Cardano.Contexts.Bytes` for each input.

```ada
function Verify_ML_DSA_44 (Key, Message, Signature : Bytes) return Boolean
  with Global => null;
```

Put the verification logic in a separate SPARK unit so GNATprove can analyze it independently of the existing libsodium bindings. Start with a scalar implementation and fixed-size working buffers. Until a target has a tested implementation, `spc` must reject the call with a source location.

1. **Check the inputs.** Require a 1,312-byte raw public key and a 2,420-byte raw signature before converting to fixed-size arrays. Accept empty messages and slices whose first index differs from one. Return `False` on malformed input or an invalid signature.
2. **Implement pure verification.** Follow [FIPS 204, Algorithms 3 and 8](https://nvlpubs.nist.gov/nistpubs/fips/nist.fips.204.pdf). Use the empty context and absorb `00 00` before the message exactly once. Stream the message through [FIPS 202](https://csrc.nist.gov/pubs/fips/202/final) SHAKE256. Implement SHAKE128 for matrix expansion and continue squeezing each sampler's stream as needed.
3. **Reconstruct the commitment.** Check hint counts, strictly increasing positions within each polynomial and zero padding. Enforce the strict response bound. Implement modular polynomial arithmetic, the forward and inverse number theoretic transforms, and hint application. Compare all 32 bytes of the recomputed challenge.

**Acceptance.** Pin the [NIST ACVP](https://github.com/usnistgov/ACVP-Server) vector revision, applicable test IDs, [FIPS 204 errata](https://csrc.nist.gov/pubs/fips/204/final) and an independent verifier version. Record expected outcomes before running the tests. Require agreement on every applicable vector and generated case. Include a reproducible command and report the following cases separately.

| Area | Required cases |
| --- | --- |
| Message handling | Empty, embedded zeros, boundaries around SHAKE rate blocks, multiple blocks and equivalent Ada slices |
| Rejection | Wrong key, changed message, altered challenge, short and long encodings, nonempty-context and prehashed signatures presented to the pure API |
| Internal checks | Duplicate or out-of-order hints, decreasing or excessive counts, nonzero padding, response magnitudes immediately below and at the limit, sampler continuation |

### Reproduce native verification

Use the repository's pinned GNAT 16.1.0, GNATprove 16.1.0 and UPLC tools with libsodium on the linker path. Set `OPENSSL` to an OpenSSL 3.5.9 executable if it is outside PATH. From the repository root run

```sh
M11_EXPORT=1 alr -n exec -- scripts/m11-check
alr -n exec -- python3 tests/m11/negative.py
alr -n exec -- gnatprove -P library/cardano_contracts.gpr --subdirs=m11 -u cardano-shake.adb cardano-ml_dsa_44.adb --level=1 --prover=cvc5,z3 --timeout=3 --checks-as-errors=on -j2 --no-inlining
```

The first command downloads two digest-checked files from [ACVP revision c719d09](https://github.com/usnistgov/ACVP-Server/tree/c719d09ba78c58c8a2083f0967c23fafb2e088bc/gen-val/json-files/ML-DSA-sigVer-FIPS204). The [NIST errata spreadsheet](https://csrc.nist.gov/files/pubs/fips/204/final/docs/fips-204-potential-updates.xlsx) reviewed for this run has SHA-256 `5bc93ce63bc647e6d1d456cb2d3a171426c15aca4a7a0e0edd40d08b7a34c793`.

- Group 1 cases 2 and 6 are the pure, empty-context tests. Both reject. The other 13 external pure cases and all 15 external prehash cases reject when presented to this API. Groups 7 and 8 use internal interfaces.
- OpenSSL creates a temporary test key and signs 13 messages with lengths 0, 1, 69–71, 135–137, 167–169, 272 and 1,025 bytes. For empty input the CLI receives the two domain bytes with its automatic encoding disabled. Each valid signature has changed-key, changed-message and changed-challenge controls. Four malformed lengths bring the total to 86. Native verification accepts 13 and rejects 73. OpenSSL independently checks the 84 cases with well-sized public keys. The other two fail the raw input length rule.
- The 4,108 encoding assertions cover every response position at both signs of the strict bound, sparse hints, padding, lengths and shifted slices. Thirty SHAKE comparisons against Python hashlib check contiguous and fragmented reads of 513 bytes. Each matrix polynomial consumes at least 768 bytes across five or more SHAKE128 blocks.
- The optional export writes public fixtures under `build/m11`. Reruns generate fresh signatures. The compiler rejection fixture must fail at line 15, column 26.

## M11.2 · Establish what the native proofs cover

GNATprove discharged 171 of 173 checks, including 114 runtime checks, all initialization checks and the reduction postcondition. The command exits with status 1 because termination of the challenge and matrix rejection samplers depends on future SHAKE output. Both streams continue until an acceptable sample appears. No assumption or suppression hides these obligations. The negative control changes the modulus to Q + 1 in a temporary source copy and requires a range failure at the changed line.

The proof covers the two SPARK units. The public wrapper, transform equivalence, SHAKE equivalence, end-to-end cryptographic correctness and side-channel resistance require separate evidence. Input lengths, hint positions and rejection sampling affect control flow. The verifier handles public data only and compares all 32 challenge bytes.

On Apple Silicon, GNAT 16.1.0 with `-O2 -gnata -gnato -fstack-usage` measured a median 0.244 ms over 13 valid inputs in one run. The compiler reported static frames of 19,168 bytes for verification, 2,464 for encoding checks, 2,128 for the transform and 272 for the permutation. These frame sizes exclude runtime and caller overhead. The four transformed responses occupy 8,192 bytes and the three working polynomials another 6,144 bytes within the verifier. Message absorption streams directly from the caller.

## M11.3 · Compare a Plutus V3 verifier

Layer 1 targets report a source-located diagnostic. The feasibility probe uses an independently compiled [improve.blue baseline](https://github.com/Ryun1/improve.blue/tree/92dd78a8cef3687788ae4f7ab76dc2436046521e/challenges/plutus-ml-dsa-44/baseline) as an experimental reference. It has 9,824 Flat bytes. The scripts check the input digest. With the challenge's `uplc-judge`, the repository's pinned `uplc` and the `scripts/m2-setup-oracle` tools on PATH, set `BASELINE` to the baseline's `program.flat.hex` and run after exporting the native cases

```sh
python3 tests/m11/compare_uplc.py "$BASELINE"
python3 tests/m11/spend_probe.py "$BASELINE"
```

The standalone comparison uses protocol 11, uplc crate 1.1.24, cost model SHA-256 `6b74a19b00bcca178a4c723c0ce871d41fc5c5a417d738798faea60930961b4e`. The offline spend uses the M9 protocol 10 profile and a valid one-byte message. Its synthetic redeemer supplies all three arguments. This is a cost probe with no ownership check.

The 13,882-byte unsigned transaction contained a 9,869-byte script envelope payload. The pinned ledger exhausted memory. Re-evaluating the same transaction with only the two diagnostic limits increased produced the following result for script `75473486406f8dac55b2345e4081a7e5039b1b3da097a2dcfb763130`. Costs vary with the fixture.

| Resource | Required | Pinned maximum | Excess |
| --- | ---: | ---: | ---: |
| CPU steps | 459,608,944,478 | 10,000,000,000 | 449,608,944,478 |
| Memory units | 1,401,118,208 | 14,000,000 | 1,387,118,208 |

Keep compiler lowering and signed network deployment open until a backend fits the budget. A successful offline evaluation with enlarged limits cannot authorize deployment.

## M11.4 · Demonstrate hybrid escrow authorization

Bind both public keys to the locked policy. Require **both** detached signatures over one canonical, versioned message reconstructed from the transaction. Include a deployment domain, the consumed output reference, action, recipient, full value and validity interval. Exclude signature bytes from the signed message. Preserve the [escrow payout and deadline rules](escrow-assurance.md).

Test release and refund on distinct locks. Reject each signature alone, substituted keys, altered terms and replay against another input. Compare the policy with an independent Aiken implementation using the same [offline ledger cases](ledger-testing.md). Bind the independent review and measurements to the script hash. Require a full spend within the target limits on a [disposable local network](../README.md#run-a-signed-lock-and-spend-on-a-local-cardano-network), then on Preview with the same compiled script. Keep this stage open if either network cannot run the complete spend.

## CIP-0206 tracking

**13 December 2026 — Proposed.** Keep native ML-DSA-44 as the reference implementation. Keep the raw UPLC verifier restricted to Hydra after the measured Layer 1 budget failure. The [CIP-0206 activation criteria](https://cips.cardano.org/cip/CIP-0206#path-to-active) require a hard fork and cost model parameters.

- [ ] Resume M11.3 when a released Plutus evaluator supports `verifyMlDsaSignature` with a calibrated cost model. Record the evaluator release, language version, protocol version and cost model digest.
- [ ] Validate raw lengths before constructing versioned envelopes. Run the CIP vectors and all 86 native comparison cases. Record malformed-envelope evaluation errors separately from Boolean rejections.
- [ ] Measure a complete spend under the target network limits. Record the script hash, transaction size and remaining CPU and memory. Keep the compiler diagnostic for unsupported targets.
- [ ] Resume M11.4 when the verification spend fits. Measure the full hybrid escrow again, then confirm signed local spends before testing the same script on Preview after network activation.
