# SPDX-License-Identifier: Apache-2.0
# File: composite_profile_check.py
# Abstract: Check byte-array constraints, nested discriminants and Ada component selection.

from pathlib import Path
import tempfile

from action_check import ledger
from payment_cases import record
from payment_record_check import data_term
from uplc_tools import apply_constants, run


def compile_function(work, name, declaration, *, spending=False):
    source = work / (name.lower() + ".adb")
    source.write_text(f"with Shapes; use Shapes;\nfunction {name} {declaration}\nend {name};\n",
                      encoding="ascii")
    output = source.with_suffix(".plutus" if spending else ".uplc")
    target = ("--target", "plutus-v3-spending") if spending else ()
    run(work, "spc", source, *target, "-o", output)
    return output


def raw(work, program, expected, *arguments):
    result = apply_constants(work, program, *arguments)
    if expected is None:
        good = result.returncode == 1 and (
            "The machine terminated because of an error" in result.stderr
            or "Type mismatch: expected: bytestring" in result.stderr)
    else:
        good = result.returncode == 0 and result.stdout.strip() == f"(con {expected})"
    if not good:
        raise RuntimeError(f"{program.stem} {arguments}: expected {expected}, got {result}")


def check_bytes(work):
    size = compile_function(work, "Size", "(D : Bytes) return Integer is begin return D'Length;")
    raw(work, size, "integer 0", "bytestring #")
    raw(work, size, "integer 3", "bytestring #01ff00")
    raw(work, size, None, "integer 2")

    constrained = compile_function(work, "Narrow", "(D : Bytes) return Hash is begin return D;")
    raw(work, constrained, "bytestring #ffaa", "bytestring #ffaa")
    raw(work, constrained, None, "bytestring #ff")
    constrained_local = compile_function(
        work, "Strict_Local",
        "(D : Bytes) return Boolean is X : constant Hash := D; begin return True;")
    raw(work, constrained_local, "bool True", "bytestring #aabb")
    raw(work, constrained_local, None, "bytestring #aabbcc")

    pred = compile_function(work, "Compare_Bytes",
                            "(D : Hash; R : Bytes) return Boolean is begin return D = R;",
                            spending=True)
    for datum, redeemer, expected in (
        ({"bytes": "aaff"}, {"bytes": "aaff"}, True),
        ({"bytes": "aaee"}, {"bytes": "aaff"}, False),
        ({"bytes": "aa"}, {"bytes": "aa"}, False),
        ({"int": 2}, {"bytes": "aaff"}, False),
        ({"bytes": "aaff"}, {"list": []}, False),
    ):
        ledger(work, pred, datum, redeemer, expected)


def check_variants(work):
    empty = "data (Constr 0 [])"
    absent = "data (Constr 1 [Constr 0 [I 18]])"
    present = "data (Constr 1 [Constr 1 [I 18, B #00ff]])"
    malformed = "data (Constr 1 [Constr 1 [I 18, B #00]])"
    guarded = compile_function(work, "Guarded", """(D : Packet) return Boolean is
begin
   return (case D.Has_Item is
              when False => False,
              when True => D.Item.Common = 18 and then D.Item.Present
                and then D.Item.Value'Length = 2);""")
    for datum, expected in ((empty, "bool False"), (absent, "bool False"),
                            (present, "bool True"), (malformed, None)):
        raw(work, guarded, expected, datum)

    selection = compile_function(work, "Strict_Selection", """(D : Packet) return Boolean is
begin
   return (case D.Item.Present is when others => True);""")
    raw(work, selection, None, empty)
    raw(work, selection, "bool True", absent)
    raw(work, selection, "bool True", present)
    raw(work, selection, None, malformed)


def check_component_length(work):
    # Use ordinary standalone bodies, the source form accepted by the compiler.
    # An inactive component raises even when its byte subtype has known width.
    programs = {}
    for name, formal, field in (("Direct_Width", "Maybe", "D.Value"),
                                ("Nested_Width", "Packet", "D.Item.Value")):
        body = f"(D : {formal}; R : Integer) return Boolean is begin return {field}'Length = R;"
        programs[name] = (compile_function(work, name, body),
                          compile_function(work, name, body, spending=True))

    absent = "(Present => False, Common => 18)"
    present = "(Present => True, Common => 18, Value => (0, 255))"
    absent_data = record(18)
    present_data = record(18, {"bytes": "00ff"}, tag=1)
    cases = (("Direct_Width", absent, absent_data, 2, None),
             ("Direct_Width", present, present_data, 2, True),
             ("Direct_Width", present, present_data, 3, False),
             ("Nested_Width", "(Has_Item => False)", record(), 2, None),
             ("Nested_Width", f"(Has_Item => True, Item => {absent})", record(absent_data, tag=1), 2, None),
             ("Nested_Width", f"(Has_Item => True, Item => {present})", record(present_data, tag=1), 2, True))

    native = work / "native_widths.adb"
    native.write_text("with Ada.Text_IO; use Ada.Text_IO; with Shapes; use Shapes;\n"
                      "with Direct_Width; with Nested_Width;\nprocedure Native_Widths is begin\n"
                      + "".join(f"begin Put_Line ({entry} ({value}, {requested})'Image); "
                                'exception when Constraint_Error => Put_Line ("RAISED"); end;\n'
                                for entry, value, _, requested, _ in cases)
                      + "end Native_Widths;\n", encoding="ascii")
    run(work, "gnatmake", "-q", "-gnat2022", "-gnata", "-gnato11", native)
    observed = run(work, work / "native_widths").stdout.splitlines()
    if observed != ["RAISED" if expected is None else str(expected).upper()
                    for _, _, _, _, expected in cases]:
        raise RuntimeError(f"unexpected native discriminant checks for byte component lengths: {observed}")

    for entry, _, datum, requested, expected in cases:
        program, envelope = programs[entry]
        raw(work, program, None if expected is None else f"bool {expected}",
            f"data ({data_term(datum)})", f"integer {requested}")
        ledger(work, envelope, datum, {"int": requested}, expected is True)


def check_byte_declarations(work):
    spec = work / "shapes.ads"
    source = work / "size.adb"
    for bounds in ("1 .. 2", "Standard.Positive range 1 .. 2"):
        spec.write_text(f"""with Interfaces;
package Shapes is
   type Bytes is array ({bounds}) of Interfaces.Unsigned_8;
end Shapes;
""", encoding="ascii")
        size = compile_function(work, "Size", "(D : Bytes) return Integer is begin return D'Length;")
        raw(work, size, "integer 2", "bytestring #1234")
        raw(work, size, None, "bytestring #")

    # An enum named Unsigned_8 in this package hides the use-visible modular
    # type, and an enum named Positive hides Standard.Positive as an index.
    for name, element, diagnostic in (
        ("Unsigned_8", "Unsigned_8", "Interfaces.Unsigned_8 elements"),
        ("Positive", "Interfaces.Unsigned_8", "Standard.Positive indexes"),
    ):
        spec.write_text(f"""with Interfaces; use Interfaces;
package Shapes is
   type {name} is (First, Second);
   type Bytes is array (Positive range <>) of {element};
end Shapes;
""", encoding="ascii")
        result = run(work, "spc", source, check=False)
        if result.returncode == 0 or diagnostic not in result.stderr:
            raise RuntimeError(f"expected a byte array type rejection: {result.stderr}")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="spc-composite-") as scratch:
        work = Path(scratch)
        (work / "shapes.ads").write_text("""with Interfaces;
package Shapes is
   type Bytes is array (Positive range <>) of Interfaces.Unsigned_8;
   subtype Hash is Bytes (1 .. 2);
   type Maybe (Present : Boolean := False) is record
      Common : Integer;
      case Present is
         when False => null;
         when True => Value : Hash;
      end case;
   end record;
   type Packet (Has_Item : Boolean := False) is record
      case Has_Item is
         when True => Item : Maybe;
         when False => null;
      end case;
   end record;
end Shapes;
""", encoding="ascii")
        check_bytes(work)
        check_variants(work)
        check_component_length(work)
        check_byte_declarations(work)
    print("Byte constraints, nested variants and strict component selection passed.")
