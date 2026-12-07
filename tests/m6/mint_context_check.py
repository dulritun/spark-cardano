# SPDX-License-Identifier: Apache-2.0
# File: mint_context_check.py
# Abstract: Compare native minting decisions with raw UPLC and exercise the
#   serialized policy's deployment parameters and minting-purpose boundary.

import json
from pathlib import Path
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
EXAMPLE = ROOT / "examples/minting"
sys.path.insert(0, str(ROOT / "tests/m2"))
from context_examples import constr
from uplc_tools import apply_constants, run

ISSUER, OWN, OTHER = (byte * 28 for byte in ("01", "03", "04"))
NAME = "746b"
PROJECT = [ROOT / "scripts/spc", "build", EXAMPLE / "minting.gpr", "--entry", "Issued_Token"]
TARGET = ["--target", "plutus-v3-minting"]


def mapping(entries):
    return "Map [" + ", ".join(f"(B #{key}, {value})" for key, value in entries) + "]"


def asset(name, quantity):
    return mapping([(name, f"I {quantity}")])


def context(mint, signer="issuer", redeemer="I 0", purpose=None, field_count=16,
            inputs="List []", reference_inputs="List []"):
    signers = {"issuer": [ISSUER], "other": [OTHER], "none": []}[signer]
    interval = constr(0, constr(0, constr(0), constr(1)), constr(0, constr(2), constr(1)))
    fields = [inputs, reference_inputs, "List []", "I 0", mint, "List []", "Map []", interval,
              "List [" + ", ".join("B #" + key for key in signers) + "]", "Map []", "Map []",
              "B #" + "00" * 32, "Map []", "List []", constr(1), constr(1), "I 0"]
    return constr(0, constr(0, *fields[:field_count]), redeemer, purpose or constr(0, "B #" + OWN))


def evaluate_wire(work, path, data, expected):
    cek = apply_constants(work, path, "data (" + data + ")", version="1.1.0")
    if expected:
        ok = cek.returncode == 0 and cek.stdout.strip() == "(con unit ())"
    else:
        ok = cek.returncode == 1 and "The machine terminated because of an error" in cek.stderr
    if not ok:
        raise RuntimeError(f"expected {expected} for {data}: {cek}")


def decode(work, envelope):
    path = work / "ledger-script.uplc"
    run(work, "uplc", "convert", "--if", "hex", "--of", "textual", "-o", path,
        source=json.loads(envelope)["cborHex"])
    return path


def check(work):
    def params(issuer, name):
        return ["--param-bytes", issuer, "--param-bytes", name]

    args = params(ISSUER, NAME)
    native = "native_mint_driver"
    run(work, "gnatmake", "-q", "-gnat2022", "-gnata", "-gnato11", "-I" + str(ROOT / "library"),
        "-I" + str(EXAMPLE), ROOT / "tests/m6" / (native + ".adb"))
    raw = work / "mint.uplc"
    run(work, *PROJECT, "-o", raw)
    envelope = run(work, *PROJECT, *TARGET, *args).stdout
    if envelope != run(work, ROOT / "scripts/spc", EXAMPLE / "issued_token.adb", *TARGET, *args).stdout:
        raise RuntimeError("direct and GPR minting builds differ")
    wire = decode(work, envelope)
    cases = [(0, 1, "issuer", "single", True), (1, -1, "issuer", "single", True),
             (1, -1, "issuer", "other", True), (0, 1, "issuer", "other", True),
             (0, 1, "issuer", "missing", False), (0, 1, "issuer", "extra", False),
             (0, 1, "issuer", "wrong", False), (0, 1, "none", "single", False),
             (1, -1, "other", "single", False), (0, 0, "issuer", "single", False),
             (0, 2, "issuer", "single", False), (1, -2, "issuer", "single", False),
             (0, -1, "issuer", "single", False), (1, 1, "issuer", "single", False),
             (2, 1, "issuer", "single", False)]
    for action, qty, signer, mode, expected in cases:
        tokens = [(OTHER, asset(NAME, 1))] if mode in ("other", "missing") else []
        if mode != "missing":
            names = [("7478" if mode == "wrong" else NAME, f"I {qty}")]
            if mode == "extra":
                names.append(("78", "I 2"))
            tokens.append((OWN, mapping(names)))
        data = context(mapping(tokens), signer, f"I {action}")
        outcome = run(work, work / native, str(action), str(qty), signer, mode).stdout.strip()
        cek = apply_constants(work, raw, "bytestring #" + ISSUER, "bytestring #" + NAME,
                              f"integer {action}", "data (" + data + ")")
        if outcome != str(expected).upper() or cek.returncode or cek.stdout.strip() != f"(con bool {expected})":
            raise RuntimeError(f"{(action, qty, signer, mode)}: native {outcome}, UPLC {cek}")
        evaluate_wire(work, wire, data, expected)

    own_entry = (OWN, asset(NAME, 1))
    valid = mapping([own_entry])
    for mint in [mapping([own_entry, own_entry]), mapping([(OWN, mapping([(NAME, "I 1"), (NAME, "I 1")]))]),
                 mapping([("00", asset(NAME, 1)), own_entry]), mapping([(OWN, "I 1")]), "List []"]:
        evaluate_wire(work, wire, context(mint), False)
    evaluate_wire(work, wire, context(mapping([own_entry, (OTHER, asset(NAME, 9))])), True)
    for action in ["I 2147483648", "B #", constr(0), "I -1"]:
        evaluate_wire(work, wire, context(valid, redeemer=action), False)

    invalid_arguments = [
        ([], "one --param-bytes"), (["--param-bytes", ISSUER], "one --param-bytes"),
        ([*args, "--param-bytes", "00"], "one --param-bytes"),
        (params("00", NAME), "length differs from the Ada formal"),
        (params(ISSUER, "00" * 33), "0 to 32 hexadecimal bytes"),
        (params(ISSUER, "0"), "0 to 32 hexadecimal bytes"), (params(ISSUER, "gg"), "0 to 32 hexadecimal bytes")]
    for bad, diagnostic in invalid_arguments:
        output = work / "preserved.plutus"
        output.write_bytes(b"existing")
        result = run(work, *PROJECT, *TARGET, *bad, "-o", output, check=False)
        if result.returncode == 0 or diagnostic not in result.stderr or output.read_bytes() != b"existing":
            raise RuntimeError(f"expected {diagnostic!r} for {bad}: {result.stderr}")

    for issuer, name in [(OTHER, NAME), (ISSUER, ""), (ISSUER, "ff" * 32)]:
        replacement = run(work, *PROJECT, *TARGET, *params(issuer, name)).stdout
        if replacement == envelope:
            raise RuntimeError("changing a deployment parameter must change the policy bytes")
        path = decode(work, replacement)
        evaluate_wire(work, path, context(mapping([(OWN, asset(name, 1))]),
                                          "issuer" if issuer == ISSUER else "other"), True)
        evaluate_wire(work, path, context(valid), False)

    # A reusable policy can take the signed ledger quantity as its redeemer.
    # Zero is invalid even if a synthetic context contains a zero mint entry.
    amount = work / "quantity_matches.adb"
    amount.write_text("with Ada.Numerics.Big_Numbers.Big_Integers; with Cardano.Contexts;\n"
                      "function Quantity_Matches (Name : Cardano.Contexts.Bytes; "
                      "Q : Ada.Numerics.Big_Numbers.Big_Integers.Big_Integer; "
                      "C : Cardano.Contexts.Minting_Context) return Boolean is begin "
                      "return Cardano.Contexts.Mints_Exactly (C, Name, Q); end Quantity_Matches;")
    path = decode(work, run(work, ROOT / "scripts/spc", amount, *TARGET, "--param-bytes", NAME).stdout)
    for q in [0, -(2**100), 2**100]:
        evaluate_wire(work, path, context(mapping([(OWN, asset(NAME, q))]), redeemer=f"I {q}"), q != 0)

    # Each serialized target requires the corresponding entry signature.
    for source, target, diagnostic in [
            (EXAMPLE / "issued_token.adb", "plutus-v3-spending", "spending entry must take"),
            (ROOT / "examples/escrow/escrow.adb", "plutus-v3-minting", "minting entry requires")]:
        output = work / "preserved.plutus"
        output.write_bytes(b"existing")
        result = run(work, ROOT / "scripts/spc", source, "--target", target, "-o", output, check=False)
        if result.returncode == 0 or diagnostic not in result.stderr or output.read_bytes() != b"existing":
            raise RuntimeError(f"{target} expected {diagnostic!r}: {result.stderr}")

    # Even an unused enum redeemer and unused context are checked on entry.
    (work / "actions.ads").write_text("package Actions is type Action is (Issue, Burn); end Actions;")
    constant = work / "constant_policy.adb"
    constant.write_text("with Actions; with Cardano.Contexts;\n"
                        "function Constant_Policy (A : Actions.Action; C : Cardano.Contexts.Minting_Context)"
                        " return Boolean is begin return True; end Constant_Policy;")
    path = decode(work, run(work, ROOT / "scripts/spc", constant, *TARGET).stdout)
    for ordinal in [0, 1, 2, -1, 2**80]:
        evaluate_wire(work, path, context(valid, redeemer=f"I {ordinal}"), ordinal in (0, 1))
    for data in [context(valid, purpose=constr(1, "B #" + OWN)), context(valid, purpose=constr(0)),
                 context(valid, purpose=constr(0, "I 0")), context(valid, purpose=constr(0, "B #01")),
                 context(valid, purpose=constr(0, "B #" + OWN, "I 0")), context(valid, field_count=15),
                 context(valid, field_count=17), "List []"]:
        evaluate_wire(work, path, data, False)
    print(f"{len(cases)} native, raw UPLC and serialized policy decisions matched. "
          "Minting-purpose, wire-format and deployment parameter checks passed.")


if __name__ == "__main__":
    try:
        with tempfile.TemporaryDirectory(prefix="spc-m6-mint-") as directory:
            check(Path(directory))
    except (OSError, ValueError, RuntimeError) as error:
        sys.exit(str(error))
