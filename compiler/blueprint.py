# SPDX-License-Identifier: Apache-2.0
# File: blueprint.py
# Abstract: Describe the Ada frontend's checked spending interface in CIP-57
#   format and attach the ledger-serialized Plutus V3 validator.

import hashlib
import json

from plutus_envelope import serialized_code

SCHEMA_URI = "https://cips.cardano.org/cips/cip57/schemas/plutus-blueprint.json"
INT_MIN = -(2**31)
INT_MAX = 2**31 - 1


def spending_blueprint(entry, version, metadata, program):
    wire = json.loads(metadata)
    literals = sorted(wire["enum"], key=wire["enum"].get)
    definitions = {}

    def reference(item):
        if "record" in item:
            record = wire["records"][item["record"] - 1]
            key = wire["package"] + "/" + record["name"]
            if key not in definitions:
                definitions[key] = record_schema(record)
        else:
            kind = item["type"]
            if kind == "int32":
                key = "Int32"
                value = {"dataType": "integer", "minimum": INT_MIN, "maximum": INT_MAX}
            elif kind == "integer":
                key = "BigInteger"
                value = {"dataType": "integer"}
            elif kind == "bytes":
                width = item["width"]
                key = "Bytes" if width < 0 else f"Bytes{width}"
                value = {"dataType": "bytes", "maxLength": INT_MAX if width < 0 else width}
                if width >= 0:
                    value["minLength"] = width
            elif kind == "enum":
                key = wire["package"] + "/" + wire["enumName"]
                # Keep the scalar discriminant visible to blueprint readers
                # whose top-level oneOf support is restricted to constructors.
                alternatives = [{"title": literal, "dataType": "integer", "minimum": i, "maximum": i}
                                for i, literal in enumerate(literals)]
                value = {"dataType": "integer", "minimum": 0, "maximum": len(literals) - 1,
                         "allOf": [{"oneOf": alternatives}]}
            else:
                raise ValueError(f"unsupported spending argument type: {kind}")
            definitions[key] = value
        return {"$ref": "#/definitions/" + key.replace("/", "~1")}

    def record_schema(record):
        if record["tags"] == "enum":
            names = literals
        elif record["tags"] == "boolean":
            names = ["false", "true"]
        else:
            names = [record["name"]]
        constructors = []
        for i, name in enumerate(names):
            fields = [{"title": f["name"], **reference(f)}
                      for f in record["fields"] if f["tag"] in (-1, i)]
            constructors.append({"title": name, "dataType": "constructor", "index": i, "fields": fields})
        return {"anyOf": constructors}

    def argument(item):
        return {"title": item["name"], "purpose": "spend", "schema": reference(item)}

    code = serialized_code(program)
    script_hash = hashlib.blake2b(b"\x03" + bytes.fromhex(code), digest_size=28).hexdigest()
    validator = {"title": entry + ".spend", "datum": argument(wire["datum"]),
                 "redeemer": argument(wire["redeemer"]), "compiledCode": code, "hash": script_hash}
    blueprint = {"$schema": SCHEMA_URI, "preamble": {"title": entry, "version": version, "plutusVersion": "v3"},
                 "validators": [validator], "definitions": definitions}
    return json.dumps(blueprint, indent=2) + "\n"
