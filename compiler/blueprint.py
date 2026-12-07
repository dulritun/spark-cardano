# SPDX-License-Identifier: Apache-2.0
# File: blueprint.py
# Abstract: Describe the Ada frontend's checked validator interface in CIP-57
#   format and attach the ledger-serialized Plutus V3 validator.

import hashlib
import json

from plutus_envelope import serialized_code

SCHEMA_URI = "https://cips.cardano.org/cips/cip57/schemas/plutus-blueprint.json"
INT_MIN = -(2**31)
INT_MAX = 2**31 - 1


def contract_blueprint(entry, version, metadata, program, applied):
    wire = json.loads(metadata)
    purpose = wire["purpose"]
    literals = sorted(wire["enum"], key=wire["enum"].get)
    definitions = {}

    def reference(item, deployment=False):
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
            elif kind == "data":
                key, value = "Data", {}
            elif kind == "output_reference":
                key = "Cardano.Transactions/Output_Reference"
                fields = [{"title": "transaction_id", **reference({"type": "bytes", "width": 32})},
                          {"title": "index", **reference({"type": "output_index"})}]
                value = {"anyOf": [{"title": "output_reference", "dataType": "constructor",
                                    "index": 0, "fields": fields}]}
            elif kind == "output_index":
                key = "Cardano.Transactions/Output_Index"
                value = {"dataType": "integer", "minimum": 0, "maximum": 65535}
            elif kind == "bytes":
                width = item["width"]
                if width < 0:
                    key = "DeploymentBytes" if deployment else "Bytes"
                    maximum = 32 if deployment else INT_MAX
                else:
                    if deployment and width > 32:
                        raise ValueError("policy deployment parameters must permit at most 32 bytes")
                    key, maximum = f"Bytes{width}", width
                value = {"dataType": "bytes", "maxLength": maximum}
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
                raise ValueError(f"unsupported blueprint argument type: {kind}")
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

    def argument(item, deployment=False):
        result = {"title": item["name"]}
        # CIP-57's optional purpose field currently enumerates only these
        # four strings. The validator title identifies a V3 governance entry.
        if purpose in ("spend", "mint", "withdraw", "publish"):
            result["purpose"] = purpose
        result["schema"] = reference(item, deployment)
        return result

    code = serialized_code(program)
    script_hash = hashlib.blake2b(b"\x03" + bytes.fromhex(code), digest_size=28).hexdigest()
    validator = {"title": entry + "." + purpose}
    if purpose == "spend":
        validator["datum"] = argument(wire["datum"])
    validator["redeemer"] = argument(wire["redeemer"])
    if purpose != "spend" and applied < len(wire["parameters"]):
        validator["parameters"] = [argument(item, deployment=True) for item in wire["parameters"][applied:]]
    validator.update(compiledCode=code, hash=script_hash)
    blueprint = {"$schema": SCHEMA_URI, "preamble": {"title": entry, "version": version, "plutusVersion": "v3"},
                 "validators": [validator], "definitions": definitions}
    return json.dumps(blueprint, indent=2) + "\n"


def project_blueprint(documents, project):
    """Combine blueprints in canonical entry order and keep references local."""
    combined = json.loads(documents[0])
    combined["preamble"]["title"] = project
    for text in documents[1:]:
        document = json.loads(text)
        combined["validators"].extend(document["validators"])
        for name, schema in document["definitions"].items():
            if name in combined["definitions"] and combined["definitions"][name] != schema:
                raise ValueError(f"incompatible blueprint definitions for {name}")
            combined["definitions"][name] = schema
    return json.dumps(combined, indent=2) + "\n"
