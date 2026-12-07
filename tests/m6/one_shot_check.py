# SPDX-License-Identifier: Apache-2.0
# File: one_shot_check.py
# Abstract: Compare native and serialized one-shot minting behavior and reject
#   malformed seed parameters supplied by external blueprint consumers.

import json
from pathlib import Path
import tempfile

from mint_context_check import (EXAMPLE, OWN, ROOT, TARGET, apply_constants, asset, constr, context,
                                decode, evaluate_wire, mapping, run)

TXID = "01" * 32
TOKEN = "535043"


def check_reference_fields(work):
    # A legal Ada caller sees a 32-byte transaction ID and a bounded integer.
    # Exercise each selector and nominal record equality in raw UPLC.
    source = work / "check_reference.adb"
    source.write_text("""with Cardano.Contexts; use type Cardano.Contexts.Bytes;
with Cardano.Transactions; use type Cardano.Transactions.Output_Reference;
function Check_Reference (Seed, Other : Cardano.Transactions.Output_Reference;
                          Id : Cardano.Contexts.Bytes; Index : Integer;
                          Ctx : Cardano.Contexts.Minting_Context) return Boolean is
begin
   return Seed.Transaction_Id = Id and then Seed.Transaction_Id'Length = 32
     and then Seed.Index = Index and then Seed = Other;
end Check_Reference;
""")
    raw = work / "check-reference.uplc"
    run(work, ROOT / "scripts/spc", source, "-o", raw)
    target = "data (" + context("Map []") + ")"
    other_id = "02" * 32
    for index in (0, 65535):
        seed = "data (" + constr(0, "B #" + TXID, f"I {index}") + ")"
        sibling_index = 1 if index == 0 else 0
        sibling = "data (" + constr(0, "B #" + TXID, f"I {sibling_index}") + ")"
        for other, txid, expected_index, expected in [
            (seed, TXID, index, True), (seed, other_id, index, False),
            (seed, TXID, -1, False), (sibling, TXID, index, False),
        ]:
            result = apply_constants(work, raw, seed, other, "bytestring #" + txid,
                                     f"integer {expected_index}", target)
            assert result.returncode == 0 and result.stdout.strip() == f"(con bool {expected})", result
    # Supplying just the first formal must check its shape before any other
    # parameter, redeemer, or context is supplied.
    for bad in (constr(0, "B #ff", "I 0"), constr(0, "B #" + TXID, "I 65536")):
        result = apply_constants(work, raw, f"data ({bad})")
        assert result.returncode == 1 and "machine terminated because of an error" in result.stderr, result


def check_parameter_boundaries(work):
    source = work / "constant_seed.adb"
    source.write_text("""with Cardano.Contexts; with Cardano.Transactions;
function Constant_Seed (Seed : Cardano.Transactions.Output_Reference;
                        Action : Integer; Ctx : Cardano.Contexts.Minting_Context)
  return Boolean is begin return True; end Constant_Seed;
""")
    blueprint = json.loads(run(work, ROOT / "scripts/spc", source, "--target", "cip57").stdout)
    template, = blueprint["validators"]
    raw = decode(work, json.dumps({"cborHex": template["compiledCode"]}))
    # External consumers may bypass the schema. Applying an invalid record
    # alone must fail, even when this policy never uses the parameter.
    for record in (constr(0, "B #ff", "I 0"), constr(0, "B #" + TXID, "I -1"),
                   constr(0, "B #" + TXID, "I 65536"), constr(1, "B #" + TXID, "I 0")):
        result = apply_constants(work, raw, f"data ({record})", version="1.1.0")
        assert result.returncode == 1 and "machine terminated because of an error" in result.stderr, result
    maximum = constr(0, "B #" + TXID, "I 65535")
    result = apply_constants(work, raw, f"data ({maximum})", "data (" + context("Map []") + ")", version="1.1.0")
    assert result.returncode == 0 and result.stdout.strip() == "(con unit ())", result

    # The initial serialized profile supports the reference as a deployment
    # parameter. Other positions must fail before replacing an existing output.
    for formals, target in [
        ("D : Cardano.Transactions.Output_Reference; R : Integer", "plutus-v3-spending"),
        ("D : Integer; R : Cardano.Transactions.Output_Reference", "plutus-v3-spending"),
        ("R : Cardano.Transactions.Output_Reference; C : Cardano.Contexts.Minting_Context", "plutus-v3-minting"),
    ]:
        source.write_text("with Cardano.Contexts; with Cardano.Transactions;\n"
                          f"function Constant_Seed ({formals}) return Boolean is begin return True; end Constant_Seed;")
        for requested in (target, "cip57"):
            existing = work / "preserved.json"
            existing.write_bytes(b"preserved")
            result = run(work, ROOT / "scripts/spc", source, "--target", requested, "-o", existing, check=False)
            message = "spending entry must take" if target == "plutus-v3-spending" else "minting entry requires"
            assert result.returncode and message in result.stderr and existing.read_bytes() == b"preserved", result


def check(work):
    check_reference_fields(work)
    check_parameter_boundaries(work)
    native = "native_one_shot"
    run(work, "gnatmake", "-q", "-gnat2022", "-gnata", "-gnato11", "-I" + str(ROOT / "library"),
        "-I" + str(EXAMPLE), ROOT / "tests/m6" / (native + ".adb"))
    run(work, work / native)
    command = [ROOT / "scripts/spc", "build", EXAMPLE / "minting.gpr", "--entry", "One_Shot"]
    params = ["--param-output-reference", TXID + "#0", "--param-data-bytes", TOKEN]
    wire = decode(work, run(work, *command, *TARGET, *params).stdout)
    mint = mapping([(OWN, asset(TOKEN, 1))])
    nothing = constr(1)
    address = constr(0, constr(0, "B #" + OWN), nothing)
    resolved = constr(0, address, "Map [(B #, Map [(B #, I 5000000)])]", constr(0), nothing)
    seed = constr(0, "B #" + TXID, "I 0")
    sibling = constr(0, "B #" + TXID, "I 1")
    other = constr(0, "B #" + "02" * 32, "I 0")

    def inputs(*refs):
        return "List [" + ", ".join(constr(0, ref, resolved) for ref in refs) + "]"

    for ordinary, references, expected in [
        ([seed], [], True), ([sibling], [], False), ([other], [], False),
        ([other, sibling, seed], [], True), ([sibling], [seed], False), ([], [], False),
    ]:
        evaluate_wire(work, wire, context(mint, inputs=inputs(*ordinary),
                                          reference_inputs=inputs(*references)), expected)
    for name, quantity in [(TOKEN, 2), (TOKEN, -1), ("ff", 1)]:
        evaluate_wire(work, wire, context(mapping([(OWN, asset(name, quantity))]), inputs=inputs(seed)), False)

    # An external consumer can apply arbitrary Plutus Data to a template,
    # independently of the parameter parser and CIP-57 schema.
    template, = json.loads(run(work, *command, "--target", "cip57").stdout)["validators"]
    raw = decode(work, json.dumps({"cborHex": template["compiledCode"]}))
    cases = [(seed, True), (constr(1, "B #" + TXID, "I 0"), False), (constr(0, "B #" + TXID), False),
             (constr(0, "B #" + TXID, "I 0", "I 0"), False), (constr(0, "B #01", "I 0"), False),
             (constr(0, "I 1", "I 0"), False), (constr(0, "B #" + TXID, "B #"), False),
             (constr(0, "B #" + TXID, "I -1"), False), (constr(0, "B #" + TXID, "I 65536"), False)]
    for record, expected in cases:
        tx = context(mint, inputs=inputs(record))
        result = apply_constants(work, raw, f"data ({record})", f"data (B #{TOKEN})",
                                 f"data ({tx})", version="1.1.0")
        if expected:
            assert result.returncode == 0 and result.stdout.strip() == "(con unit ())", result
        else:
            assert result.returncode == 1 and "machine terminated because of an error" in result.stderr, result


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="spc-one-shot-") as directory:
        check(Path(directory))
    print("Native one-shot policy, serialized minting and external parameter checks passed.")
