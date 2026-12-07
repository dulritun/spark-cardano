# SPDX-License-Identifier: Apache-2.0
# File: typed_input_wire.py
# Abstract: Check strict typed input decoding, ordinary-input isolation and
#   lazy lookups on synthetic Plutus V3 spending contexts.

from pathlib import Path
import sys
import tempfile

from mint_context_check import ROOT, apply_constants, constr, run

sys.path.insert(0, str(ROOT / "tests/m5"))
from context_check import BUYER, NOTHING, OTHER, OWN, SCRIPT, Spend, context_fields

COIN = "Map [(B #, I 5000000)]"
VALUE = f"Map [(B #, {COIN})]"
CREDENTIAL = constr(1, SCRIPT)
ADDRESS = constr(0, CREDENTIAL, NOTHING)


def output(address=ADDRESS, value=VALUE):
    return constr(0, address, value, constr(0), NOTHING)


def ledger(inputs, own=OWN, references=()):
    fields, _, _ = context_fields(Spend())
    fields[0] = "List [" + ", ".join(inputs) + "]"
    fields[1] = "List [" + ", ".join(references) + "]"
    return constr(0, constr(0, *fields), "I 0", constr(1, own, constr(0, "I 0")))


def cases():
    selected = constr(0, OWN, output())
    sibling = constr(0, OTHER, output())
    yield "qualified amount", ledger([selected]), True
    yield "one short with rich sibling", ledger([
        sibling, constr(0, OWN, output(value="Map [(B #, Map [(B #, I 4999999)])]"))]), False
    yield "only reference input", ledger([sibling], references=[selected]), None
    yield "duplicate selected ref", ledger([selected, sibling, selected]), None
    yield "unrelated resolved output unprojected", ledger([constr(0, OTHER, "I 1"), selected]), True
    bad = constr(0, "B #" + "07" * 32, "I 65536")
    yield "malformed own ref", ledger([selected], own=bad), None
    yield "malformed visited ref after match", ledger([selected, constr(0, bad, output())]), None
    yield "input extra field", ledger([constr(0, OWN, output(), "I 0")]), None
    yield "short output", ledger([constr(0, OWN, constr(0, ADDRESS, VALUE, NOTHING))]), None
    for name, value in [
        ("missing currency", "Map []"), ("non-map value", "List []"),
        ("missing ADA name", "Map [(B #, Map [])]"),
        ("duplicate ADA currency", f"Map [(B #, {COIN}), (B #, {COIN})]"),
        ("duplicate ADA name", "Map [(B #, Map [(B #, I 5000000), (B #, I 1)])]"),
        ("nonempty ADA name", "Map [(B #, Map [(B #ff, I 5000000)])]"),
        ("wrong quantity type", "Map [(B #, Map [(B #, B #01)])]"),
        ("negative quantity", "Map [(B #, Map [(B #, I -1)])]"),
        ("wrong policy width", f"Map [(B #01, Map []), (B #, {COIN})]"),
        ("asset map wrong kind", f"Map [(B #, {COIN}), ({SCRIPT}, List [])]"),
    ]:
        yield name, ledger([constr(0, OWN, output(value=value))]), None
    token = f"({SCRIPT}, Map [(B #, I 6000000)])"
    for name, assets, expected in [
        ("asset ahead of ADA", f"{token}, (B #, {COIN})", True),
        ("asset quantity cannot cover short ADA", f"(B #, Map [(B #, I 4999999)]), {token}", False),
    ]:
        yield name, ledger([constr(0, OWN, output(value=f"Map [{assets}]"))]), expected

    for name, address, expected in [
        ("key payment credential", constr(0, constr(0, BUYER), NOTHING), False),
        ("invalid payment tag", constr(0, constr(2, SCRIPT), NOTHING), None),
        ("wrong hash width", constr(0, constr(1, "B #"), NOTHING), None),
        ("extra credential field", constr(0, constr(1, SCRIPT, SCRIPT), NOTHING), None),
        ("missing staking option", constr(0, CREDENTIAL), None),
        ("invalid staking option", constr(0, CREDENTIAL, constr(2)), None),
        ("extra field in absent stake", constr(0, CREDENTIAL, constr(1, NOTHING)), None),
        ("invalid nested staking hash", constr(0, CREDENTIAL, constr(0, constr(0, constr(1, "B #")))), None),
        ("hashed staking credential", constr(0, CREDENTIAL, constr(0, constr(0, constr(1, SCRIPT)))), True),
        ("staking pointer", constr(0, CREDENTIAL, constr(0, constr(1, "I 888", "I 1", "I 2"))), True),
        ("negative pointer component", constr(0, CREDENTIAL, constr(0, constr(1, "I 1", "I -1", "I 0"))), None),
    ]:
        yield name, ledger([constr(0, OWN, output(address=address))]), expected


def expect(work, program, ctx, datum, expected, name):
    result = apply_constants(work, program, f"integer {datum}", "integer 0", f"data ({ctx})")
    if expected is None:
        ok = result.returncode == 1 and "machine terminated because of an error" in result.stderr
    else:
        ok = result.returncode == 0 and result.stdout.strip() == f"(con bool {expected})"
    if not ok:
        raise RuntimeError(f"{name}: expected {expected}, got {result.stdout} {result.stderr}")


def check(work):
    raw = work / "minimum.uplc"
    run(work, ROOT / "scripts/spc", "build", ROOT / "examples/transaction/transaction.gpr",
        "--entry", "Minimum_Input", "-o", raw)
    for name, ctx, expected in cases():
        expect(work, raw, ctx, 0, expected, name)
    source = work / "lazy_input.adb"
    source.write_text("""with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;
with Cardano.Contexts; with Cardano.Transactions;
function Lazy_Input (D, R : Integer; Ctx : Cardano.Contexts.Spending_Context) return Boolean is
begin
   return D = 0 or else Cardano.Transactions.Input_At
     (Ctx, Cardano.Transactions.Own_Reference (Ctx)).Resolved.Lovelace >= 5_000_000;
end Lazy_Input;
""", encoding="ascii")
    run(work, ROOT / "scripts/spc", source, "-o", raw)
    expect(work, raw, ledger([]), 0, True, "short-circuited missing input")
    expect(work, raw, ledger([]), 1, None, "required missing input")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="spc-input-wire-") as folder:
        check(Path(folder))
    print("Typed input and output wire checks passed.")
