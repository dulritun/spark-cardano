# SPDX-License-Identifier: Apache-2.0
# File: release_check.py
# Abstract: Exercise the Hydra envelope with fresh detached signatures over
# synthetic spending contexts. No ledger or funded wallet is required.

import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

openssl = os.environ.get("OPENSSL", "openssl")
script = json.loads(Path("build/m13/authorize.plutus").read_text())
program = subprocess.check_output(["uplc","convert","--if","hex","--of","textual"],
                                  input=script["cborHex"],text=True)
term = re.fullmatch(r"\(program\s+1\.1\.0\s+(.+)\)\s*",program,re.S).group(1)


def pair(folder, algorithm, size):
    key = folder/algorithm
    subprocess.run([openssl,"genpkey","-algorithm",algorithm,"-out",key],check=True)
    public = subprocess.check_output([openssl,"pkey","-in",key,"-pubout","-outform","DER"])
    signature = subprocess.check_output([openssl,"pkeyutl","-sign","-rawin","-inkey",key,
                                         "-in",folder/"message"])
    return public[-size:],signature


with tempfile.TemporaryDirectory() as directory:
    folder = Path(directory)
    # Domain, TxOutRef (32 zero bytes, index zero), empty outputs list.
    (folder/"message").write_bytes(b"HQ1\x00"+bytes.fromhex("d8799f5820"+"00"*32+"00ff80"))
    signer, classical = pair(folder,"ED25519",32)
    public, quantum = pair(folder,"ML-DSA-44",1312)


cases = []


def check(label, accept=False, index=0, outputs="List []", ed=signer, pk=public,
          digest=hashlib.sha256(public).digest(), sig=classical, ml=quantum, extra="", datum_extra=""):
    own = f"Constr 0 [B #{'00'*32}, I {index}]"
    datum = f"Constr 0 [B #{ed.hex()}, B #{digest.hex()}{datum_extra}]"
    redeemer = f"List [B #{pk.hex()}, B #{ml.hex()}, B #{sig.hex()}{extra}]"
    info = "Constr 0 [I 0,I 0,"+outputs+",I 0"*13+"]"
    purpose = f"Constr 1 [{own}, Constr 0 [{datum}]]"
    context = f"Constr 0 [{info}, {redeemer}, {purpose}]"
    cases.append(dict(label=label, context=context, accept=accept))
    applied = f"(program 1.1.0 [{term} (con data ({context}))])"
    result = subprocess.run(["uplc","evaluate","-R","1000000000000:3000000000"],
                            input=applied,text=True,capture_output=True)
    if accept:
        if result.returncode or "(con unit ())" not in result.stdout:
            raise ValueError((label,result.stdout[:200],result.stderr[:200]))
    elif not result.returncode or "machine terminated because of an error" not in result.stderr.lower():
        raise ValueError((label,result.stdout[:200],result.stderr[:200]))
    print(label,"accepted" if accept else "rejected")


check("release",True)
check("different input",index=1)
check("different outputs",outputs="List [I 0]")
check("changed digest",digest=bytes(32))
check("changed signer",ed=bytes(32))
check("short key",pk=public[:-1])
check("short signature",sig=classical[:-1])
check("invalid ML signature",ml=bytes([quantum[0]^1])+quantum[1:])
check("extra redeemer field",extra=", I 0")

check("extra datum field",datum_extra=", I 0")
check("invalid Ed25519 signature",sig=bytes([classical[0]^1])+classical[1:])

Path("build/m13/contexts.json").write_text(json.dumps(cases))

# The M11 fixture uses the public key as both key and message.
ordinary = json.loads(subprocess.check_output(
    ["scripts/spc", "tests/m11/native_only.adb", "--target", "hydra"]))
raw = subprocess.check_output(["uplc","convert","--if","hex","--of","textual"],
                              input=ordinary["cborHex"],text=True)
predicate = raw.split("1.1.0",1)[1].strip()[:-1]
with tempfile.TemporaryDirectory() as directory:
    key = Path(directory)/"ml"
    subprocess.run([openssl,"genpkey","-algorithm","ML-DSA-44","-out",key],check=True)
    pk = subprocess.check_output([openssl,"pkey","-in",key,"-pubout","-outform","DER"])[-1312:]
    payload = Path(directory)/"message"
    payload.write_bytes(pk)
    signature = subprocess.check_output([openssl,"pkeyutl","-sign","-rawin","-inkey",key,"-in",payload])
for sig in [signature,signature[:-1]]:
    data = f"Constr 0 [I 0, B #{sig.hex()}, Constr 1 [I 0, Constr 0 [B #{pk.hex()}]]]"
    result = subprocess.run(["uplc","evaluate","-R","1000000000000:3000000000"],
                            input=f"(program 1.1.0 [{predicate} (con data ({data}))])",
                            capture_output=True,text=True)
    if sig == signature:
        if result.returncode or "(con unit ())" not in result.stdout:
            raise ValueError("Expected a valid Hydra spend")
    elif not result.returncode or "machine terminated because of an error" not in result.stderr.lower():
        raise ValueError("Expected a rejected Hydra spend")
print("Ordinary Hydra spending accepted valid and rejected truncated signature")
