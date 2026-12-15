# SPDX-License-Identifier: Apache-2.0
# File: check_verify.py
# Abstract: Compare native pure ML-DSA-44 with pinned ACVP vectors and OpenSSL.

import hashlib
import json
import os
from pathlib import Path
import statistics
import subprocess
import tempfile
import urllib.request

revision = "c719d09ba78c58c8a2083f0967c23fafb2e088bc"
base = f"https://raw.githubusercontent.com/usnistgov/ACVP-Server/{revision}/gen-val/json-files/ML-DSA-sigVer-FIPS204"
openssl = os.environ.get("OPENSSL", "openssl")


def vectors(name, digest):
    path = Path(f"build/m11/{name}.json")
    if not path.exists():
        with urllib.request.urlopen(f"{base}/{name}.json", timeout=60) as response:
            path.write_bytes(response.read())
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != digest:
        raise ValueError(f"Unexpected ACVP file {name}")
    return json.loads(data)["testGroups"]


def run(*args):
    return subprocess.check_output([openssl, *args])


def changed(data):
    return bytes([data[0] ^ 1]) + data[1:]


groups = vectors("prompt", "c079f98addbde09bb8a577fa37683fa592a32e82ea116f1de21c91eda8c8c9bb")
results = vectors("expectedResults", "09404115e6ae01df4d7da39d26923f5e7d0f4f4aa8337968e06151ec322e4013")
expected = {t["tcId"]: t["testPassed"] for g in results for t in g["tests"]}
cases = []
for group in groups[:2]:
    for test in group["tests"]:
        number = test["tcId"]
        applicable = group["preHash"] == "pure" and not test["context"]
        fields = [bytes.fromhex(test[k]) for k in ("pk", "message", "signature")]
        cases.append((f"ACVP {number}", *fields, applicable and expected[number]))

version = run("version").decode().strip()
print(version)
if not version.startswith("OpenSSL 3.5.9 "):
    raise SystemExit("Set OPENSSL to OpenSSL 3.5.9")
with tempfile.TemporaryDirectory() as directory:
    root = Path(directory)
    key, public, message, signature = [root / n for n in ("key", "pub", "msg", "sig")]
    run("genpkey", "-algorithm", "ML-DSA-44", "-out", key)
    header = bytes.fromhex("30820532300b06096086480165030403110382052100")
    der = run("pkey", "-in", key, "-pubout", "-outform", "DER")
    if not der.startswith(header):
        raise ValueError("Unexpected ML-DSA-44 key format")
    pk = der[len(header):]
    for size in (0, 1, 69, 70, 71, 135, 136, 137, 167, 168, 169, 272, 1025):
        msg = (bytes(range(256)) * 5)[:size]
        message.write_bytes(msg or b"\0\0")
        sig = run("pkeyutl", "-sign", "-rawin", "-inkey", key, "-in", message,
                  *([] if msg else ["-pkeyopt", "message-encoding:0"]))
        cases.extend([
            (f"valid {size}", pk, msg, sig, True),
            (f"key {size}", changed(pk), msg, sig, False),
            (f"message {size}", pk, msg + b"\0", sig, False),
            (f"challenge {size}", pk, msg, changed(sig), False),
        ])
    for label, raw, signed in [("short key", pk[:-1], sig), ("long key", pk+b"\0", sig),
                               ("short sig", pk, sig[:-1]), ("long sig", pk, sig+b"\0")]:
        cases.append((label, raw, msg, signed, False))

    payload = []
    for label, raw, msg, signed, want in cases:
        public.write_bytes(header + raw)
        message.write_bytes(msg or b"\0\0")
        signature.write_bytes(signed)
        if len(raw) == 1312:
            result = subprocess.run([openssl, "pkeyutl", "-verify", "-rawin", "-pubin",
                                     "-inkey", public, "-keyform", "DER", "-in", message,
                                     "-sigfile", signature,
                                     *([] if msg else ["-pkeyopt", "message-encoding:0"])], capture_output=True)
            if result.returncode != int(not want):
                raise ValueError((label, result.stdout, result.stderr))
        payload.extend([raw.hex(), msg.hex(), signed.hex()])
    output = subprocess.check_output(["build/m11/check_verify"], text=True,
                                     input="\n".join(payload) + "\n").splitlines()
    if len(output) != len(cases):
        raise ValueError("Incomplete native output")
    accepted_times = []
    for case, line in zip(cases, output):
        actual, elapsed = line.split()
        if case[-1]:
            accepted_times.append(float(elapsed))
        if actual != str(case[-1]).upper():
            raise ValueError((case[0], actual))
    print(f"Median valid verification {statistics.median(accepted_times)*1000:.3f} ms")
    print(f"{len(cases)} native cases passed, {sum(c[-1] for c in cases)} accepted")

if os.environ.get("M11_EXPORT"):
    # Only public, ephemeral test material goes into the evaluator corpus.
    records = [{"id": label.replace(" ", "."), "args": [{"bytes": b.hex()} for b in (raw, msg, signed)]}
               for label, raw, msg, signed, want in cases]
    Path("build/m11/cases.json").write_text(json.dumps({"cases": records}))
    Path("build/m11/expected.json").write_text(json.dumps(
        {r["id"]: c[-1] for r, c in zip(records, cases)}))
