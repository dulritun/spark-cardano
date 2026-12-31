# SPDX-License-Identifier: Apache-2.0
# File: deployment_check.py
# Abstract: Check policy specialization and independent Data application to a template.

import json
from pathlib import Path
import tempfile

from mint_context_check import ROOT, apply_constants, context, decode, evaluate_wire, run

SOURCE = ROOT / "tests/m6/configured_policy.adb"
BOUNDS = ["--param-record", '{"maximum":4,"minimum":-2}']
EXCLUDED = ["--param-integer", "0"]
MINT = "plutus-v3-minting"


def check(work):
    def compile_policy(*args, target="cip57", error=None, source=SOURCE):
        result = run(work, ROOT / "scripts/spc", source, "--target", target, *args, check=not error)
        if error:
            assert result.returncode and error in result.stderr, result.stderr
            return
        doc = json.loads(result.stdout)
        return doc["validators"][0] if target == "cip57" else doc

    template = compile_policy()
    partial = compile_policy(*BOUNDS)
    full = compile_policy(*BOUNDS, *EXCLUDED)
    assert [a["title"] for a in template["parameters"]] == ["bounds", "excluded"]
    assert partial["parameters"] == template["parameters"][1:]
    assert "parameters" not in full
    assert len({v["hash"] for v in (template, partial, full)}) == 3
    envelope = compile_policy(*BOUNDS, *EXCLUDED, target=MINT)
    assert envelope["cborHex"] == full["compiledCode"]
    wire = decode(work, json.dumps(envelope))
    for n in [-3, -2, -1, 0, 1, 4, 5]:
        evaluate_wire(work, wire, context("Map []", redeemer=f"I {n}"), -2 <= n <= 4 and n != 0)

    wire = decode(work, json.dumps({"cborHex": template["compiledCode"]}))
    for bounds, excluded, expected in [
        ("Constr 0 [I -2, I 4]", "I 0", True),
        ("Constr 1 [I -2, I 4]", "I 0", False),
        ("Constr 0 [I -2]", "I 0", False),
        ("Constr 0 [I -2, I 4, I 0]", "I 0", False),
        ("Constr 0 [I -2, I 2147483648]", "I 0", False),
        ("Constr 0 [I -2, I 4]", "I -2147483649", False),
        ("Constr 0 [I -2, I 4]", "B #00", False),
    ]:
        result = apply_constants(work, wire, f"data ({bounds})", f"data ({excluded})",
                                 "data (" + context("Map []", redeemer="I 1") + ")", version="1.1.0")
        if expected:
            assert result.returncode == 0 and result.stdout.strip() == "(con unit ())", result
        else:
            assert result.returncode == 1 and "machine terminated because of an error" in result.stderr, result

    for value in ["-2147483648", "2147483647"]:
        compile_policy(*BOUNDS, "--param-integer", value)
    for value in ["-2147483649", "2147483648"]:
        compile_policy(*BOUNDS, "--param-integer", value, error="outside the blueprint range")
    compile_policy(*BOUNDS, "--param-integer", "0x10", error="signed decimal")
    compile_policy(*EXCLUDED, error="type differs")
    compile_policy(*BOUNDS, target=MINT, error="one argument per")
    compile_policy(*BOUNDS, *EXCLUDED, target="plutus-v3-voting", error="matching policy")
    for obj, error in [('{"minimum":2}', "fields differ"), ('{"minimum":true,"maximum":2}', "range"),
                       ('{"maximum":2,"minimum":1,"minimum":1}', "duplicate"),
                       ('{"minimum":0,"maximum":2,"extra":3}', "fields differ")]:
        compile_policy("--param-record", obj, error=error)

    # Nested record with a fixed-length byte field followed by a scalar.
    (work / "settings.ads").write_text("""with Cardano.Contexts;
package Settings with SPARK_Mode is
   type Range_Info is record
      Low, High : Integer;
   end record;
   type Config is record
      Allowed : Range_Info;
      Owner : Cardano.Contexts.Key_Hash;
   end record;
end Settings;
""")
    mixed = work / "mixed_policy.adb"
    mixed.write_text("""with Settings;
with Cardano.Contexts;
use type Cardano.Contexts.Bytes;
function Mixed_Policy (Config : Settings.Config; Owner : Cardano.Contexts.Key_Hash;
   Action : Integer; Ctx : Cardano.Contexts.Minting_Context) return Boolean with SPARK_Mode is
begin
   return Config.Owner = Owner and then Action >= Config.Allowed.Low and then Action <= Config.Allowed.High;
end Mixed_Policy;
""")
    obj = {"owner": "ab" * 28, "allowed": {"high": 5, "low": 0}}
    for key in ["ab", "cd"]:
        envelope = compile_policy("--param-record", json.dumps(obj), "--param-data-bytes", key * 28,
                                  source=mixed, target=MINT)
        evaluate_wire(work, decode(work, json.dumps(envelope)), context("Map []"), key == "ab")
    obj["owner"] = "ab" * 27
    compile_policy("--param-record", json.dumps(obj), source=mixed, error="declared length")

    # Exercise the same variant layout used for record datums.
    spec = ROOT / "tests/m2/fixtures/escrow_data_types.ads"
    (work / spec.name).write_bytes(spec.read_bytes())
    variant = work / "optional_limit.adb"
    variant.write_text("""with Escrow_Data_Types;
with Cardano.Contexts;
with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;
function Optional_Limit (Limit : Escrow_Data_Types.Maybe_Amount;
   Action : Integer; Ctx : Cardano.Contexts.Minting_Context) return Boolean with SPARK_Mode is
begin
   return Limit.Present and then Limit.Value = 5;
end Optional_Limit;
""")
    for obj, expected in [({"$constructor": 0}, False), ({"$constructor": 1, "value": 5}, True)]:
        envelope = compile_policy("--param-record", json.dumps(obj), source=variant, target=MINT)
        evaluate_wire(work, decode(work, json.dumps(envelope)), context("Map []"), expected)
    compile_policy("--param-record", '{"value":5}', source=variant, error="missing record $constructor")

    # A standalone arbitrary-precision parameter must survive conversion through Data.
    source = work / "large_parameter.adb"
    source.write_text("""with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;
with Cardano.Contexts;
function Large_Parameter (Limit : Big_Integer; Action : Integer;
   Ctx : Cardano.Contexts.Minting_Context) return Boolean with SPARK_Mode is
begin
   return Limit = 18446744073709551616 and then Action = 0;
end Large_Parameter;
""")
    for n in [2**64, 2**64 - 1]:
        envelope = compile_policy("--param-integer", str(n), source=source, target=MINT)
        evaluate_wire(work, decode(work, json.dumps(envelope)), context("Map []"), n == 2**64)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        check(Path(directory))
    print("Record, Integer and big integer deployment checks passed.")
