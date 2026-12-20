#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# File: blueprint_check.py
# Abstract: Consume public spending blueprints, encode script data and verify
#   the resulting scripts and transactions using independent Cardano tools.

import argparse
import json
from pathlib import Path
import runpy
import shutil
import stat
import subprocess
import sys
import tempfile
from types import SimpleNamespace
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tests/m5"))
import escrow_ledger
sys.path.insert(0, str(ROOT / "tests/m6"))
import mint_ledger
import purpose_ledger
from data_check import asset_ledger_cases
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


def minting_checks(directory, validate, aiken):
    project = ROOT / "examples/contracts.gpr"
    mint = ["spc", "build", project, "--entry", "Issued_Token"]
    target = ["--target", "cip57"]
    issuer = ["--param-data-bytes", mint_ledger.ISSUER]
    token = ["--param-data-bytes", mint_ledger.ASSET_NAME]

    def document(*params):
        doc = json.loads(checked(*mint, *target, *params))
        if validate:
            validate(doc)
        return doc, doc["validators"][0]

    template, unbound = document()
    assert "datum" not in unbound and unbound["title"] == "issued_token.mint"
    assert unbound["redeemer"]["purpose"] == "mint" and resolve(template, unbound["redeemer"]["schema"])["dataType"] == "integer"
    assert [p["title"] for p in unbound["parameters"]] == ["issuer", "token"]
    assert all(p["purpose"] == "mint" for p in unbound["parameters"])
    assert [resolve(template, p["schema"]) for p in unbound["parameters"]] == [
        {"dataType": "bytes", "minLength": 28, "maxLength": 28}, {"dataType": "bytes", "maxLength": 32}]

    _, partial = document(*issuer)
    assert [p["title"] for p in partial["parameters"]] == ["token"]
    _, bound = document(*issuer, *token)
    assert "parameters" not in bound and len({v["hash"] for v in (unbound, partial, bound)}) == 3
    for incomplete in (unbound, partial):
        policy = save(directory / "unapplied.plutus",
                      {"type": "PlutusScriptV3", "description": "", "cborHex": incomplete["compiledCode"]})
        first = next(mint_ledger.ledger_cases(policy, directory))
        assert first["expected"] == "accepted" and first["actual"]["result"] == "rejected"
    envelope = directory / "applied.plutus"
    checked(*mint, "--target", "plutus-v3-minting", *issuer, *token, "-o", envelope)
    assert json.loads(envelope.read_bytes())["cborHex"] == bound["compiledCode"]
    assert checked("cardano-cli", "hash", "script", "--script-file", envelope) == bound["hash"]
    for arguments in [token, [*issuer, "--param-data-bytes", "ff" * 33], [*issuer, *token, *token]]:
        assert run(*mint, *target, *arguments).returncode
    assert run(*mint, "--target", "plutus-v3-minting", *issuer).returncode

    if aiken:
        # Aiken's apply command expects a project manifest in its working
        # directory. Applying CBOR Data must agree bit-for-bit with SPC.
        (directory / "aiken.toml").write_text('name = "spc/check"\nversion = "0.0.0"\n'
                                              'compiler = "v1.1.24"\nplutus = "v3"\n')
        blueprint = save(directory / "plutus.json", template)
        for cbor, expected in [("581c" + mint_ledger.ISSUER, partial), ("43" + mint_ledger.ASSET_NAME, bound)]:
            next_path = directory / "applied.json"
            subprocess.run([aiken, "blueprint", "apply", cbor, "-o", next_path.name],
                           cwd=directory, check=True, capture_output=True)
            next_path.replace(blueprint)
            val, = json.loads(blueprint.read_bytes())["validators"]
            assert (val["compiledCode"], val["hash"]) == (expected["compiledCode"], expected["hash"])
        envelope = save(directory / "converted.plutus", json.loads(checked(aiken, "blueprint", "convert", directory)))
        assert checked("cardano-cli", "hash", "script", "--script-file", envelope) == bound["hash"]

    cases = list(mint_ledger.ledger_cases(envelope, directory))
    assert len(cases) == 18 and all(case["actual"]["result"] == case["expected"] for case in cases)

    entries = ["--entry", "Escrow", "--entry", "Issued_Token"]
    together = checked("spc", "build", project, *target, *entries)
    assert together == checked("spc", "build", project, *target, *entries[2:], *entries[:2])
    full = json.loads(together)
    if validate:
        validate(full)
    assert [v["title"] for v in full["validators"]] == ["escrow.spend", "issued_token.mint"]
    assert full["validators"][1] == unbound
    for v in full["validators"]:
        assert resolve(full, v["redeemer"]["schema"])["dataType"] == "integer"
    assert run("spc", "build", project, *target, *entries, *issuer).returncode
    assert run("spc", "build", project, *target, *entries[:2], "--entry", "ESCROW").returncode


def output_reference_checks(directory, validate, aiken):
    mint = ["spc", "build", ROOT / "examples/minting/minting.gpr", "--entry", "One_Shot"]
    target = ["--target", "cip57"]
    tx_id = bytes(range(32)).hex()
    seed = ["--param-output-reference", tx_id + "#65535"]
    token = ["--param-data-bytes", "535043"]
    template, partial, bound = (json.loads(checked(*mint, *target, *args))
                                for args in ([], seed, [*seed, *token]))
    if validate:
        for doc in (template, partial, bound):
            validate(doc)
    unbound, = template["validators"]
    assert [p["title"] for p in unbound["parameters"]] == ["seed", "token"]
    schema = unbound["parameters"][0]["schema"]
    constructor, = resolve(template, schema)["anyOf"]
    assert (constructor["index"], constructor["title"]) == (0, "output_reference")
    digest, index = constructor["fields"]
    assert [digest["title"], index["title"]] == ["transaction_id", "index"]
    assert resolve(template, digest) == {"dataType": "bytes", "minLength": 32, "maxLength": 32}
    assert resolve(template, index) == {"dataType": "integer", "minimum": 0, "maximum": 65535}
    assert encode(template, schema, ("output_reference", {"transaction_id": bytes(range(32)), "index": 65535})) == {
        "constructor": 0, "fields": [{"bytes": tx_id}, {"int": 65535}]}
    assert [p["title"] for p in partial["validators"][0]["parameters"]] == ["token"]
    final, = bound["validators"]
    assert "parameters" not in final
    envelope = json.loads(checked(*mint, "--target", "plutus-v3-minting", *seed, *token))
    assert envelope["cborHex"] == final["compiledCode"]
    sibling = json.loads(checked(*mint, *target, "--param-output-reference", tx_id + "#0", *token))
    assert sibling["validators"][0]["hash"] != final["hash"]
    if aiken:
        save(directory / "plutus.json", template)
        for cbor, expected in [("d8799f5820" + tx_id + "19ffffff", partial), ("43535043", bound)]:
            subprocess.run([aiken, "blueprint", "apply", cbor, "-o", "applied.json"],
                           cwd=directory, check=True, capture_output=True)
            (directory / "applied.json").replace(directory / "plutus.json")
            applied, = json.loads((directory / "plutus.json").read_bytes())["validators"]
            validator, = expected["validators"]
            assert (applied["compiledCode"], applied["hash"]) == (validator["compiledCode"], validator["hash"])

    invalid_seeds = [tx_id, tx_id + "#", tx_id + "#-1", tx_id + "#65536", tx_id + "#1#0",
                     tx_id + "#1e1", tx_id[:-2] + "#0", tx_id + "00#0", "zz" + tx_id[2:] + "#0"]
    invalid = [["--param-output-reference", value] for value in invalid_seeds]
    invalid.extend([token, [*seed, *seed], [*token, *seed], [*seed, "--param-bytes", "535043"]])
    output = directory / "kept-blueprint.json"
    output.write_bytes(b"original")
    for arguments in invalid:
        assert run(*mint, *target, *arguments, "-o", output).returncode
        assert output.read_bytes() == b"original"


def other_purpose_checks(directory, validate, aiken):
    names = {"rewarding": "withdraw", "certifying": "publish", "voting": "vote", "proposing": "propose",
             "multi": "else"}
    for target, entry in [*purpose_ledger.ENTRIES.items(), ("multi", "Inspect_Transaction")]:
        command = ["spc", "build", ROOT / "examples/contracts.gpr", "--entry", entry]
        template = json.loads(checked(*command, "--target", "cip57"))
        applied = json.loads(checked(*command, "--target", "cip57", "--param-data-bytes", purpose_ledger.ISSUER))
        if validate:
            validate(template)
            validate(applied)
        name = names[target]
        original, = template["validators"]
        assert original["title"] == entry.lower() + "." + name and "datum" not in original
        if entry == "Inspect_Transaction":
            assert resolve(template, original["redeemer"]["schema"]) == {}
        parameter, = original["parameters"]
        assert parameter["title"] == "issuer" and resolve(template, parameter["schema"])["minLength"] == 28
        for item in (parameter, original["redeemer"]):
            assert item.get("purpose") == (name if name in ("withdraw", "publish") else None)
        final, = applied["validators"]
        assert "parameters" not in final and original["hash"] != final["hash"]
        env = directory / (target + ".plutus")
        checked(*command, "--target", "plutus-v3-" + target, "--param-data-bytes", purpose_ledger.ISSUER, "-o", env)
        assert final["compiledCode"] == json.loads(env.read_bytes())["cborHex"]
        if aiken:
            blueprint = save(directory / "plutus.json", template)
            subprocess.run([aiken, "blueprint", "apply", "581c" + purpose_ledger.ISSUER, "-o", "applied.json"],
                           cwd=directory, check=True, capture_output=True)
            (directory / "applied.json").replace(blueprint)
            env = save(env, json.loads(checked(aiken, "blueprint", "convert", directory)))
        assert final["hash"] == checked("cardano-cli", "hash", "script", "--script-file", env)
        cases = list(purpose_ledger.ledger_cases(env, target, directory))
        assert cases and all(case["expected"] == case["actual"]["result"] for case in cases)
        print(f"{entry}: {len(cases)} blueprint-compiled Conway decisions passed.", flush=True)


def raw_spending_checks(directory, validate, aiken):
    document, validator, envelope = build(directory, ["build", ROOT / "examples/contracts.gpr",
                                                     "--entry", "Inspect_Assets"], validate)
    for role in ("datum", "redeemer"):
        assert validator[role]["schema"] == {"$ref": "#/definitions/Data"}
        assert resolve(document, validator[role]["schema"]) == {}
    if aiken:
        envelope = save(envelope, json.loads(checked(aiken, "blueprint", "convert", directory)))
        assert checked("cardano-cli", "hash", "script", "--script-file", envelope) == validator["hash"]
    cases = list(asset_ledger_cases(envelope, directory))
    assert cases and all(row["actual"]["result"] == row["expected"] for row in cases)
    print(f"Inspect_Assets: {len(cases)} blueprint-compiled Conway decisions passed.", flush=True)


def output_checks(directory):
    source = directory / "datum_matches.adb"
    shutil.copyfile(FIXTURES / source.name, source)
    alias = directory / "input-alias.json"
    alias.symlink_to(source)
    original = source.read_bytes()
    assert run("spc", source, "--target", "cip57", "-o", alias).returncode
    assert source.read_bytes() == original and alias.is_symlink()
    bad = directory / "unsupported.adb"
    shutil.copyfile(ROOT / "tests/m1/rejected/unsupported.adb", bad)
    assert run("spc", bad).stderr.startswith(f"{bad}:7:17: unsupported operator")
    output = directory / "existing.json"
    for mode in (0o644, 0o640, 0o4640):
        output.touch()
        output.chmod(mode)
        checked("spc", source, "--target", "cip57", "-o", output)
        assert json.loads(output.read_bytes())["validators"]
        assert stat.S_IMODE(output.stat().st_mode) == (mode & 0o777)
    alias.unlink()
    alias.symlink_to(output)
    previous = output.read_bytes()
    checked("spc", source, "--target", "cip57", "-o", alias)
    assert not alias.is_symlink() and stat.S_IMODE(alias.stat().st_mode) == 0o600
    assert output.read_bytes() == previous and stat.S_IMODE(output.stat().st_mode) == 0o640
    output.write_bytes(b"original blueprint")
    for args in [[source, "--backend", "python"], [ROOT / "tests/m1/fixtures/increment.adb"],
                 [source, "--param-bytes", "01"], [source, "--param-data-bytes", "01"]]:
        result = run("spc", *args, "--target", "cip57", "-o", output)
        assert result.returncode and output.read_bytes() == b"original blueprint"
        assert stat.S_IMODE(output.stat().st_mode) == 0o640
    write_output = runpy.run_path(str(ROOT / "scripts/spark-cardano"))["write_output"]
    names = set(directory.iterdir())
    with patch("os.replace", side_effect=OSError("replace failed")):
        try:
            write_output(output, "new contents")
        except OSError as exc:
            assert str(exc) == "replace failed"
        else:
            raise AssertionError("expected replacement to fail")
    assert set(directory.iterdir()) == names and output.read_bytes() == b"original blueprint"
    assert stat.S_IMODE(output.stat().st_mode) == 0o640


def deployment_checks(directory, validate, aiken):
    command = ["spc", ROOT / "tests/m6/configured_policy.adb", "--target", "cip57"]
    record = ["--param-record", '{"minimum":-2,"maximum":4}']
    documents = [json.loads(checked(*command, *args))
                 for args in ([], record, [*record, "--param-integer", "0"])]
    if validate:
        for doc in documents:
            validate(doc)
    template = documents[0]
    bounds, excluded = template["validators"][0]["parameters"]
    assert resolve(template, excluded["schema"]) == {"dataType": "integer", "minimum": -(2**31),
                                                     "maximum": 2**31 - 1}
    assert encode(template, bounds["schema"], ("limits", {"maximum": 4, "minimum": -2})) == {
        "constructor": 0, "fields": [{"int": -2}, {"int": 4}]}
    if aiken:
        (directory / "aiken.toml").write_text('name = "spc/check"\nversion = "0.0.0"\n'
                                              'compiler = "v1.1.24"\nplutus = "v3"\n')
        save(directory / "plutus.json", template)
        for cbor, doc in zip(["d8799f2104ff", "00"], documents[1:]):
            subprocess.run([aiken, "blueprint", "apply", cbor, "-o", "applied.json"],
                           cwd=directory, check=True, capture_output=True)
            (directory / "applied.json").replace(directory / "plutus.json")
            applied, = json.loads((directory / "plutus.json").read_bytes())["validators"]
            expected, = doc["validators"]
            assert (applied["compiledCode"], applied["hash"]) == (expected["compiledCode"], expected["hash"])


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--schema-dir", type=Path, help="pinned CIP-57 meta-schemas for JSON Schema validation")
    parser.add_argument("--aiken", help="also consume the blueprint with this Aiken executable")
    options = parser.parse_args()
    validate = schema_validator(options.schema_dir).validate if options.schema_dir else None
    with tempfile.TemporaryDirectory(prefix="spc-blueprint-") as temporary:
        directory = Path(temporary)
        deployment_checks(directory, validate, options.aiken)
        escrow_checks(directory, validate, options.aiken)
        spending_checks(directory, validate)
        output_checks(directory)
        minting_checks(directory, validate, options.aiken)
        output_reference_checks(directory, validate, options.aiken)
        other_purpose_checks(directory, validate, options.aiken)
        raw_spending_checks(directory, validate, options.aiken)
    print("CIP-57 project, spending, byte and output-reference parameters and 18 Conway minting decisions passed.")


if __name__ == "__main__":
    main()
