# SPDX-License-Identifier: Apache-2.0
# File: action_check.py
# Abstract: Compare typed action dispatch in Ada, raw UPLC and serialized spending scripts.

from pathlib import Path
import shutil
import sys
import tempfile
from types import SimpleNamespace

from oracle.evaluate import evaluate
from uplc_tools import apply_constants, run

TESTS = Path(__file__).resolve().parent
FIXTURES = TESTS / "fixtures"
POLICY = ((7, 0, True), (7, 1, False), (9, 0, False), (9, 1, True),
          (0, 0, False), (0, 1, False))
BAD_ORDINALS = (-1, 2, 2**100)
BAD_DATA = ({"constructor": 0, "fields": []}, {"bytes": "00"}, {"list": []}, {"map": []})


def ledger(work, envelope, datum, action, expected):
    options = SimpleNamespace(envelope=envelope, purpose="spend", datum=datum, redeemer=action,
                              steps=None, memory=None)
    result = evaluate(options, work)
    if result.get("reason", result["result"]) != ("accepted" if expected else "evaluation"):
        raise RuntimeError(f"datum {datum}, redeemer {action}: unexpected ledger result {result}")


def check_dispatch(work):
    run(work, "gnatmake", "-q", "-gnat2022", "-gnata", "-gnato11", "-I" + str(FIXTURES),
        TESTS / "native_action_driver.adb")
    build = ["spc", "build", TESTS / "contracts.gpr", "--entry", "Action_Matches"]
    raw, envelope = work / "action.uplc", work / "action.plutus"
    run(work, *build, "-o", raw)
    run(work, *build, "--target", "plutus-v3-spending", "-o", envelope)
    direct = work / "direct.plutus"
    run(work, "spc", FIXTURES / "action_matches.adb", "--target", "plutus-v3-spending", "-o", direct)
    if direct.read_bytes() != envelope.read_bytes():
        raise RuntimeError("direct and project action builds produced different scripts")

    for datum, action, expected in POLICY:
        native = run(work, work / "native_action_driver", str(datum), str(action))
        cek = apply_constants(work, raw, f"integer {datum}", f"integer {action}")
        if (native.stdout.strip() != str(expected).upper() or cek.returncode
                or cek.stdout.strip() != f"(con bool {expected})"):
            raise RuntimeError(f"datum {datum}, action {action}: native {native.stdout}, UPLC {cek}")
        ledger(work, envelope, {"int": datum}, {"int": action}, expected)
    for ordinal in BAD_ORDINALS:
        cek = apply_constants(work, raw, "integer 7", f"integer {ordinal}")
        if cek.returncode != 1 or "The machine terminated because of an error" not in cek.stderr:
            raise RuntimeError(f"expected raw UPLC to reject ordinal {ordinal}: {cek}")
        ledger(work, envelope, {"int": 7}, {"int": ordinal}, False)
    for malformed in BAD_DATA:
        ledger(work, envelope, {"int": 7}, malformed, False)
    ledger(work, envelope, None, {"int": 0}, False)


def check_choices(work):
    # Use a third action and a record in the same package. The Release and
    # Cancel arms skip an Integer addition that overflows for the maximum datum.
    (work / "terms.ads").write_text("""package Terms is
   type Action is (Release, Refund, Cancel);
   type Datum is record
      Amount : Integer;
   end record;
end Terms;
""", encoding="ascii")
    source = work / "chosen.adb"
    source.write_text("""with Terms; use Terms;
function Chosen (D : Datum; A : Action) return Boolean is
begin
   return (case A is
              when Release | Cancel => D.Amount >= 0,
              when others => D.Amount + 1 > D.Amount);
end Chosen;
""", encoding="ascii")
    envelope = work / "chosen.plutus"
    run(work, "spc", source, "--target", "plutus-v3-spending", "-o", envelope)
    datum = {"constructor": 0, "fields": [{"int": 2**31 - 1}]}
    for ordinal, expected in ((0, True), (1, False), (2, True), (3, False), (-1, False)):
        ledger(work, envelope, datum, {"int": ordinal}, expected)
    ledger(work, envelope, {"constructor": 0, "fields": [{"int": 3}]}, {"int": 1}, True)

    # An unused formal still needs a well-formed redeemer at both entry points.
    ignored = work / "ignored.adb"
    ignored.write_text("""with Terms;
function Ignored (D : Integer; A : Terms.Action) return Boolean is
begin
   return D = 7;
end Ignored;
""", encoding="ascii")
    run(work, "spc", ignored, "--target", "plutus-v3-spending", "-o", envelope)
    ledger(work, envelope, {"int": 7}, {"int": 3}, False)
    ledger(work, envelope, {"int": 7}, {"bytes": "00"}, False)
    raw = work / "ignored.uplc"
    run(work, "spc", ignored, "-o", raw)
    cek = apply_constants(work, raw, "integer 7", "integer 3")
    if cek.returncode != 1 or "The machine terminated because of an error" not in cek.stderr:
        raise RuntimeError(f"unused enum formal admitted ordinal 3: {cek}")

    # The public CLI checks Ada legality before it replaces an existing output.
    good_output = envelope.read_bytes()
    template = source.read_text(encoding="ascii")
    for choices, diagnostic in (("when Release => True", "missing case value"),
                                ("when Release => True, when Release => True, when others => False",
                                 "duplication of choice value")):
        start = template.index("when Release")
        end = template.index(");", start)
        source.write_text(template[:start] + choices + template[end:], encoding="ascii")
        result = run(work, "spc", source, "--target", "plutus-v3-spending", "-o", envelope, check=False)
        if not result.returncode or diagnostic not in result.stderr.lower() or envelope.read_bytes() != good_output:
            raise RuntimeError(f"expected rejection containing {diagnostic!r}: {result.stderr}")


def check_numeric_case(work):
    shutil.copyfile(FIXTURES / "escrow_types.ads", work / "escrow_types.ads")
    source = work / "action_amount.adb"
    source.write_text("""with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;
with Escrow_Types; use Escrow_Types;
function Action_Amount (A : Escrow_Action) return Big_Integer is
   Selected : constant Escrow_Action := A;
begin
   return (case Selected is
              when Refund => 3_000_000_000,
              when Release => -3_000_000_000);
end Action_Amount;
""", encoding="ascii")
    raw = work / "amount.uplc"
    run(work, "spc", source, "-o", raw)
    for ordinal, amount in enumerate((-3_000_000_000, 3_000_000_000)):
        result = apply_constants(work, raw, f"integer {ordinal}")
        if result.returncode or result.stdout.strip() != f"(con integer {amount})":
            raise RuntimeError(f"wrong ledger integer result for action {ordinal}: {result}")


def check_name_resolution(work):
    # The enum deliberately uses built-in type, literal and conversion names.
    spec = work / "actions.ads"
    spec.write_text("""package Actions is
   type Integer is (True, False, To_Integer, To_Big_Integer);
   type Terms is record
      Amount : Standard.Integer;
   end record;
end Actions;
""", encoding="ascii")
    source = work / "named.adb"
    body = """with Actions; use Actions;
with Ada.Numerics.Big_Numbers.Big_Integers; use Ada.Numerics.Big_Numbers.Big_Integers;
function Named (D : Integer; A : Actions.Integer) return Boolean is
begin
   return (case A is
              when True => D = 7 and then A = Actions.True,
              when False => Standard.False,
              when To_Integer => To_Integer (To_Big_Integer (D)) = 9,
              when others => A = To_Big_Integer and then Standard.True);
end Named;
"""
    source.write_text(body, encoding="ascii")
    raw = work / "named.uplc"
    run(work, "spc", source, "-o", raw)
    for datum, ordinal, expected in ((7, 0, True), (7, 1, False), (7, 2, False),
                                     (9, 2, True), (9, 3, True)):
        cek = apply_constants(work, raw, f"integer {datum}", f"integer {ordinal}")
        if cek.returncode or cek.stdout.strip() != f"(con bool {expected})":
            raise RuntimeError(f"unexpected name resolution for ordinal {ordinal}: {cek}")

    source.write_text(body.replace("Standard.False", "False"), encoding="ascii")
    error = run(work, "spc", source, check=False)
    if not error.returncode or "qualify 'false' with Standard or the enumeration package" not in error.stderr:
        raise RuntimeError(f"missing Boolean name collision diagnostic: {error.stderr}")

    source.write_text("""with Actions;
function Named (False : Actions.Integer) return Boolean is
begin
   return (case False is when Actions.True => Standard.True, when others => Standard.False);
end Named;
""", encoding="ascii")
    error = run(work, "spc", source, check=False)
    if not error.returncode or "shadowing predefined name 'false' is unsupported" not in error.stderr:
        raise RuntimeError(f"missing predefined-name shadowing diagnostic: {error.stderr}")

    source.write_text(body, encoding="ascii")
    schema = spec.read_text(encoding="ascii")
    for declaration, diagnostic in (
        (schema.replace("type Terms", "type Color is (Red, Blue); type Terms"),
         "only one enumeration type is supported"),
        (schema.replace("Amount : Standard.Integer", "Amount : Integer"),
         "record fields must be Integer or Big_Integer"),
    ):
        spec.write_text(declaration, encoding="ascii")
        error = run(work, "spc", source, check=False)
        if not error.returncode or diagnostic not in error.stderr:
            raise RuntimeError(f"expected rejection containing {diagnostic!r}: {error.stderr}")


if __name__ == "__main__":
    try:
        with tempfile.TemporaryDirectory(prefix="spc-action-") as directory:
            work = Path(directory)
            check_dispatch(work)
            check_choices(work)
            check_name_resolution(work)
            check_numeric_case(work)
        print("Typed action dispatch passed native Ada, raw UPLC, serialized ledger and rejection checks.")
    except (OSError, ValueError, RuntimeError) as error:
        sys.exit(str(error))
