# SPDX-License-Identifier: Apache-2.0
# File: crypto_ledger.py
# Abstract: Compare native and Conway ledger hashes and Ed25519 verification
#   against independent digests and the published RFC 8032 signature examples.

import hashlib
from pathlib import Path
import sys
import tempfile
from types import SimpleNamespace

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tests/m2/oracle"))
from evaluate import checked, evaluate
sys.path.insert(0, str(ROOT / "tests/m2"))
from uplc_tools import run

PROJECT = ROOT / "examples/crypto/crypto.gpr"
ENTRIES = ("Match_SHA2_256", "Match_Blake2b_224", "Match_Blake2b_256", "Check_Signature")
# Public RFC 8032 section 7.1, Ed25519 TEST SHA(abc).
KEY = "ec172b93ad5e563bf4932c70e1245034c35467ef2efd4d64ebf819683467e2bf"
SIG = ("dc2a4459e7369633a52b1bf277839a00201009a3efbf3ecb69bea2186c26b589"
       "09351fc9ac90b3ecfdfbc7c66431e0303dca179c138ac17ad9bef1177331a704")
MSG = hashlib.sha512(b"abc").hexdigest()


def vectors(entry):
    if entry == "Check_Signature":
        for label, expected, key, message, signature in [
                ("RFC 8032 SHA(abc)", True, KEY, MSG, SIG), ("wrong message", False, KEY, "00" * 64, SIG),
                ("wrong key", False, "00" * 32, MSG, SIG), ("short key", False, KEY[:-2], MSG, SIG),
                ("short signature", False, KEY, MSG, SIG[:-2]), ("invalid signature", False, KEY, MSG, "00" * 64)]:
            yield label, expected, {"constructor": 0, "fields": [{"bytes": key}, {"bytes": message}]}, \
                {"bytes": signature}, [message, key, signature]
    else:
        for message in (b"", b"abc", bytes(range(64))):
            digest = (hashlib.sha256(message) if entry == "Match_SHA2_256" else
                      hashlib.blake2b(message, digest_size=28 if entry.endswith("224") else 32)).hexdigest()
            for expected, value in [(True, digest), (False, "ff" * (len(digest) // 2))]:
                yield f"{len(message)} bytes, matching={expected}", expected, {"bytes": value}, \
                    {"bytes": message.hex()}, [message.hex(), value]


def ledger_cases(envelope, entry, work):
    for name, expected, datum, redeemer, _ in vectors(entry):
        actual = evaluate(SimpleNamespace(envelope=envelope, purpose="spend", datum=datum, redeemer=redeemer,
                                          steps=None, memory=None), work)
        yield {"case": name, "expected": "accepted" if expected else "rejected",
               "transaction": {"datum": datum, "redeemer": redeemer},
               "actual": {k: v for k, v in actual.items() if k in ("result", "reason", "steps", "memory")}}


def main():
    with tempfile.TemporaryDirectory(prefix="spc-crypto-") as tmp:
        work = Path(tmp)
        driver = work / "native_crypto_driver"
        run(work, "gnatmake", "-q", "-gnat2022", "-gnata", "-I" + str(ROOT / "library"),
            ROOT / "tests/m6/native_crypto_driver.adb")
        for entry in ENTRIES:
            envelope = work / (entry + ".plutus")
            checked(ROOT / "scripts/spc", "build", PROJECT, "--entry", entry, "--target",
                    "plutus-v3-spending", "-o", envelope)
            for case, (_, expected, _, _, args) in zip(ledger_cases(envelope, entry, work), vectors(entry)):
                if (checked(driver, entry, *args) != str(expected).upper()
                        or case["actual"]["result"] != case["expected"]
                        or case["actual"].get("reason", "evaluation") != "evaluation"):
                    raise ValueError(f"{entry}: {case}")
            print(f"{entry}: native and ledger vectors agreed.")


if __name__ == "__main__":
    main()
