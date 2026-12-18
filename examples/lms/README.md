# Experimental LMS verification

`Cardano.Crypto.Verify_LMS` verifies one RFC 8554 HSS layer with
LMS_SHA256_M32_H10 and LMOTS_SHA256_N32_W4. It returns the authenticated leaf
index from 0 through 1023, or −1 for an invalid key, message or signature.
The public key is 60 bytes and the signature is 2,512 bytes. Other LMS
parameter sets are unsupported.

The native [SPARK implementation](../../library/cardano-lms.adb) uses SHA-256.
The [compiler intrinsic](../../compiler/ada/compiler-lms.adb) emits a specialized
UPLC 1.1.0 term using protocol 11 Boolean case analysis. The compiler does not
translate the native loops directly. This API is experimental. It does not
provide signing, key management or replay protection.

Build from the repository root with `sh examples/lms/build.sh`. Run
`python3 tests/m6/lms_check.py` for fixed valid, boundary and invalid signatures in native
Ada and serialized Flat UPLC. The challenge generator, four-seed cost comparison and full
reproduction instructions are kept in the project's private comparison area.
The measured improvement is specific to this parameter set and workload.

GNATprove checks the native implementation, subject to its SHA-256 interface.
UPLC equivalence is checked through test vectors. Neither the proof nor the
regression cases establish the cryptographic security of LMS or the safety of
an entire spending validator.
