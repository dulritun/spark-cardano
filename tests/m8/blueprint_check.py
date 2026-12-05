#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# File: blueprint_check.py
# Abstract: Consume public spending blueprints, encode script data and verify
#   the resulting scripts and transactions using independent Cardano tools.

import argparse
import json
from pathlib import Path
import shutil
import sys
import tempfile
from types import SimpleNamespace

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tests/m5"))
import escrow_ledger
from evaluate import checked, evaluate, run, save

FIXTURES = ROOT / "tests/m2/fixtures"


def resolve(document, schema):
    node = document
    for part in schema["$ref"].removeprefix("#/").split("/"):
        node = node[part.replace("~1", "/").replace("~0", "~")]
    return node


def encode(document, schema, value):
    node = resolve(document, schema)
    if "anyOf" in node:
        label, members = value
        constructor, = [c for c in node["anyOf"] if c["title"] == label]
        assert set(members) == {field["title"] for field in constructor["fields"]}
        fields = [encode(document, field, members[field["title"]]) for field in constructor["fields"]]
        return {"constructor": constructor["index"], "fields": fields}
    if node["dataType"] == "integer":
        if isinstance(value, str):
            choice, = [item for item in node["allOf"][0]["oneOf"] if item["title"] == value]
            assert choice["minimum"] == choice["maximum"]
            value = choice["minimum"]
        assert node.get("minimum", value) <= value <= node.get("maximum", value)
        return {"int": value}
    assert node["dataType"] == "bytes" and node.get("minLength", 0) <= len(value) <= node["maxLength"]
    return {"bytes": value.hex()}


def schema_validator(directory):
    from jsonschema import Draft202012Validator
    from referencing import Registry, Resource

    resources = [json.loads(path.read_bytes()) for path in directory.glob("*.json")]
    registry = Registry().with_resources((s["$id"], Resource.from_contents(s)) for s in resources)
    return Draft202012Validator(json.loads((directory / "plutus-blueprint.json").read_bytes()), registry=registry)


def build(directory, source_args, validate=None, version="0.0.0"):
    path = directory / "plutus.json"
    args = ["spc", *source_args]
    checked(*args, "--target", "cip57", "--contract-version", version, "-o", path)
    document = json.loads(path.read_bytes())
    if validate:
        validate(document)
    validator, = document["validators"]
    assert document["preamble"]["version"] == version and document["preamble"]["plutusVersion"] == "v3"
    assert validator["datum"]["purpose"] == validator["redeemer"]["purpose"] == "spend"
    assert set(validator) == {"title", "datum", "redeemer", "hash", "compiledCode"}
    legacy = json.loads(checked(*args, "--target", "plutus-v3-spending"))
    assert validator["compiledCode"] == legacy["cborHex"]
    envelope = save(directory / "from-blueprint.plutus", {"type": "PlutusScriptV3",
                                                         "description": validator["title"],
                                                         "cborHex": validator["compiledCode"]})
    assert checked("cardano-cli", "hash", "script", "--script-file", envelope) == validator["hash"]
    return document, validator, envelope


def escrow_checks(directory, validate, aiken):
    project = ["build", ROOT / "examples/escrow/escrow.gpr", "--entry", "Escrow"]
    doc, validator, envelope = build(directory, project, validate, version="1.2.3")
    duplicate = checked("spc", *project, "--target", "cip57", "--contract-version", "1.2.3")
    assert (directory / "plutus.json").read_text() == duplicate + "\n"
    assert validator["title"] == "escrow.spend"
    if aiken:
        converted = json.loads(checked(aiken, "blueprint", "convert", directory))
        envelope = save(directory / "aiken.plutus", converted)
        assert checked("cardano-cli", "hash", "script", "--script-file", envelope) == validator["hash"]
    _, parties = escrow_ledger.public_identities("cardano-cli", directory)
    data = {role: bytes.fromhex(parties[role]) for role in ["buyer", "seller"]}
    data["deadline"] = escrow_ledger.DEADLINE_MS
    expected_datum = encode(doc, validator["datum"]["schema"], ("escrow_datum", data))

    # The ledger fixture independently constructs data from the policy. Check
    # the exact data used in the ledger's accepted and rejected transactions.
    examined = set()
    for case in escrow_ledger.ledger_cases(envelope, directory):
        action = case["transaction"]["action"]
        assert json.loads((directory / "datum.json").read_bytes()) == expected_datum
        encoded = encode(doc, validator["redeemer"]["schema"], ("release", "refund")[action])
        assert json.loads((directory / "redeemer.json").read_bytes()) == encoded
        assert case["actual"]["result"] == case["expected"]
        examined.add((action, case["expected"]))
        if (0, "rejected") in examined:
            break
    assert {(0, "accepted"), (1, "accepted"), (0, "rejected")} <= examined


def spending_checks(directory, validate):
    doc, validator, envelope = build(directory, [FIXTURES / "escrow_data_matches.adb"], validate)
    args = SimpleNamespace(envelope=envelope, purpose="spend", steps=None, memory=None)
    buyer, seller = bytes(range(28)), bytes(range(1, 29))
    for action, terms, accepted in [
        ("release", ("release", {"minimum": ("true", {"value": 2**90})}), True),
        ("release", ("release", {"minimum": ("false", {})}), False),
        ("refund", ("refund", {}), True),
        ("release", ("refund", {}), False),
    ]:
        fields = {"deadline": 2**90, "seller": seller, "terms": terms, "buyer": buyer}
        args.datum = encode(doc, validator["datum"]["schema"], ("escrow_datum", fields))
        args.redeemer = encode(doc, validator["redeemer"]["schema"], action)
        result = evaluate(args, directory)["result"]
        assert result == ("accepted" if accepted else "rejected")
    escrow = resolve(doc, validator["datum"]["schema"])["anyOf"][0]
    assert [field["title"] for field in escrow["fields"]] == ["buyer", "seller", "deadline", "terms"]
    for field in escrow["fields"][:2]:
        assert resolve(doc, field) == {"dataType": "bytes", "minLength": 28, "maxLength": 28}

    doc, validator, envelope = build(directory, [FIXTURES / "mixed_record_matches.adb"], validate)
    datum = resolve(doc, validator["datum"]["schema"])["anyOf"][0]
    count, amount = datum["fields"]
    assert resolve(doc, count) == {"dataType": "integer", "minimum": -(2**31), "maximum": 2**31 - 1}
    assert resolve(doc, amount) == resolve(doc, validator["redeemer"]["schema"]) == {"dataType": "integer"}
    args.envelope = envelope
    args.redeemer = {"int": 2**90}
    for value, expected in [(-(2**31), "accepted"), (2**31 - 1, "accepted"), (2**31, "rejected")]:
        args.datum = {"constructor": 0, "fields": [{"int": value}, args.redeemer]}
        assert evaluate(args, directory)["result"] == expected

    doc, validator, _ = build(directory, [FIXTURES / "datum_matches.adb"], validate)
    assert resolve(doc, validator["datum"]["schema"]) == resolve(doc, count)
    source = directory / "same_bytes.adb"
    source.write_text("""with Cardano.Contexts;
function Same_Bytes (D : Cardano.Contexts.Bytes; R : Cardano.Contexts.Key_Hash) return Boolean is
begin
   return D'Length = R'Length;
end Same_Bytes;
""")
    doc, validator, _ = build(directory, [source], validate)
    assert resolve(doc, validator["datum"]["schema"]) == {"dataType": "bytes", "maxLength": 2**31 - 1}
    assert resolve(doc, validator["redeemer"]["schema"]) == {"dataType": "bytes", "maxLength": 28, "minLength": 28}


def output_checks(directory):
    source = directory / "datum_matches.adb"
    shutil.copyfile(FIXTURES / source.name, source)
    alias = directory / "input-alias.json"
    alias.symlink_to(source)
    original = source.read_bytes()
    assert run("spc", source, "--target", "cip57", "-o", alias).returncode
    assert source.read_bytes() == original and alias.is_symlink()
    output = directory / "existing.json"
    output.write_bytes(b"original blueprint")
    for args in [[source, "--backend", "python"], [ROOT / "tests/m1/fixtures/increment.adb"],
                 [source, "--param-bytes", "01"], [ROOT / "examples/minting/issued_token.adb"]]:
        result = run("spc", *args, "--target", "cip57", "-o", output)
        assert result.returncode and output.read_bytes() == b"original blueprint"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--schema-dir", type=Path, help="pinned CIP-57 meta-schemas for JSON Schema validation")
    parser.add_argument("--aiken", help="also consume the blueprint with this Aiken executable")
    options = parser.parse_args()
    validate = schema_validator(options.schema_dir).validate if options.schema_dir else None
    with tempfile.TemporaryDirectory(prefix="spc-blueprint-") as temporary:
        directory = Path(temporary)
        escrow_checks(directory, validate, options.aiken)
        spending_checks(directory, validate)
        output_checks(directory)
    print("CIP-57 blueprint serialization, wire schemas, escrow spending and output checks passed.")


if __name__ == "__main__":
    main()
