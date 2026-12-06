# SPDX-License-Identifier: Apache-2.0
# File: context_check.py
# Abstract: Compare native Ada and raw UPLC escrow decisions on identical transaction
#   contexts and verify the compiler uses its own ledger interface.

from dataclasses import dataclass, replace
from pathlib import Path
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
EXAMPLE = ROOT / "examples/escrow"
sys.path.insert(0, str(ROOT / "tests/m2"))
from context_examples import constr
from uplc_tools import apply_constants, run

DEADLINE = 1_800_000_000_000
BUYER, SELLER, SCRIPT = ("B #" + byte * 28 for byte in ("01", "02", "03"))
NOTHING = constr(1)
OWN = constr(0, "B #" + "07" * 32, "I 0")
OTHER = constr(0, "B #" + "07" * 32, "I 1")
DATUM = constr(0, BUYER, SELLER, f"I {DEADLINE}")


@dataclass(frozen=True)
class Spend:
    action: int = 0
    signer: str = "buyer"
    lower: str = "*"
    upper: str = "0o"
    destination: str = "seller"
    lovelace: int = 10_000_000
    quantity: int = 1
    inputs: str = "single"


def bound(text, infinity):
    if text == "*":
        return constr(0, constr(infinity), constr(1))
    return constr(0, constr(1, f"I {DEADLINE + int(text[:-1])}"), constr(int(text[-1] == "c")))


def output(credential, key, stake, lovelace, quantity):
    assets = [f"(B #, Map [(B #, I {lovelace})])"]
    if quantity:
        assets.append(f"(B #{'05' * 28}, Map [(B #78, I {quantity})])")
    return constr(0, constr(0, constr(credential, key), stake), f"Map [{', '.join(assets)}]",
                  constr(0), NOTHING)


def context_fields(s):
    own = constr(0, OWN, output(0 if s.inputs == "key-own" else 1,
                                BUYER if s.inputs == "key-own" else SCRIPT, NOTHING, 10_000_000, 1))
    other_script = s.inputs.startswith("script-")
    other_out = output(int(other_script), SCRIPT if other_script else BUYER, NOTHING, 4_000_000, 0)
    other = constr(0, OTHER, other_out)
    inputs = [own, other] if s.inputs == "script-after" else [other, own]
    if s.inputs == "duplicate":
        inputs.append(own)
    if s.inputs == "missing":
        inputs = [other]
    stake = constr(0, constr(0, constr(0, BUYER))) if s.destination == "staked" else NOTHING
    payout = output(int(s.destination == "script"), BUYER if s.destination == "buyer" else SELLER,
                    stake, s.lovelace, s.quantity)
    interval = constr(0, bound(s.lower, 0), bound(s.upper, 2))
    keys = {"buyer": [BUYER], "seller": [SELLER], "both": [BUYER, SELLER], "none": []}[s.signer]
    info = [f"List [{', '.join(inputs)}]", "List []", f"List [{other_out}, {payout}]",
            "I 200000", "Map []", "List []", "Map []", interval, f"List [{', '.join(keys)}]",
            "Map []", "Map []", "B #" + "33" * 32, "Map []", "List []", NOTHING, NOTHING]
    return info, f"I {s.action}", [OWN, constr(0, DATUM)]


def context(s):
    info, redeemer, spending = context_fields(s)
    return constr(0, constr(0, *info), redeemer, constr(1, *spending))


def cases():
    release = Spend()
    refund = Spend(action=1, destination="buyer", lower="0c", upper="*")
    yield from ((release, True), (refund, True), (replace(release, signer="both", upper="-1c"), True),
                (replace(refund, lower="0o"), True), (replace(refund, lower="1c"), True))
    for changes in (dict(signer="none"), dict(signer="seller"), dict(upper="0c"), dict(upper="1o"),
                    dict(upper="*"), dict(destination="buyer"), dict(destination="staked"),
                    dict(destination="script"), dict(lovelace=9_000_000), dict(quantity=0),
                    dict(quantity=2), dict(inputs="script-before"), dict(inputs="script-after"),
                    dict(inputs="duplicate"), dict(inputs="missing"), dict(inputs="key-own")):
        yield replace(release, **changes), False
    for changes in (dict(signer="seller"), dict(lower="-1o"), dict(lower="*"), dict(destination="seller")):
        yield replace(refund, **changes), False


def check(work):
    native = "native_escrow_driver"
    run(work, "gnatmake", "-q", "-gnat2022", "-gnata", "-gnato11", "-I" + str(ROOT / "library"),
        "-I" + str(EXAMPLE), ROOT / "tests/m5" / (native + ".adb"))
    raw = work / "escrow.uplc"
    project = ["spc", "build", EXAMPLE / "escrow.gpr", "--entry", "Escrow"]
    run(work, *project, "-o", raw)
    count = 0
    for spend, expected in cases():
        result = run(work, work / native, *(str(x) for x in vars(spend).values())).stdout.strip()
        cek = apply_constants(work, raw, f"data ({DATUM})", f"integer {spend.action}",
                              f"data ({context(spend)})")
        if result != str(expected).upper() or cek.returncode or cek.stdout.strip() != f"(con bool {expected})":
            raise RuntimeError(f"{spend}: expected {expected}, native {result}, UPLC {cek.stdout} {cek.stderr}")
        count += 1
    target = ["--target", "plutus-v3-spending"]
    envelope = run(work, *project, *target).stdout
    if run(work, "spc", EXAMPLE / "escrow.adb", *target).stdout != envelope:
        raise RuntimeError("standalone source and GPR project produced different validators")
    # A locally substituted package body could make native execution disagree
    # with the compiler intrinsics, even when its specification is identical.
    for name in ("escrow.adb", "escrow_types.ads"):
        (work / name).write_bytes((EXAMPLE / name).read_bytes())
    (work / "cardano-contexts.adb").write_text("package body Cardano.Contexts is end Cardano.Contexts;")
    source = run(work, "spc", work / "escrow.adb", *target, check=False)
    if not source.returncode or "reserved Cardano contract library unit" not in source.stderr:
        raise RuntimeError(f"failed to reject substituted ledger package: {source.stderr}")
    # A GPR project can rename a library unit; inspect its resolved unit name.
    (work / "cardano-contexts.adb").rename(work / "substitute.adb")
    (work / "cardano.ads").write_bytes((ROOT / "library/cardano.ads").read_bytes())
    (work / "interface.ads").write_bytes((ROOT / "library/cardano-contexts.ads").read_bytes())
    (work / "overlay.gpr").write_text(
        'project Overlay is\n'
        '   for Source_Files use ("escrow.adb", "escrow_types.ads", "cardano.ads",\n'
        '                         "interface.ads", "substitute.adb");\n'
        '   package Naming is\n'
        '      for Spec ("Cardano.Contexts") use "interface.ads";\n'
        '      for Body ("Cardano.Contexts") use "substitute.adb";\n'
        '   end Naming;\nend Overlay;\n', encoding="ascii")
    gpr = run(work, "spc", "build", "overlay.gpr", "--entry", "Escrow", *target, check=False)
    if not gpr.returncode or "reserved Cardano contract library unit" not in gpr.stderr:
        raise RuntimeError(f"failed to reject GPR ledger package substitution: {gpr.stderr}")
    print(f"{count} native Ada/UPLC escrow decisions, project and standalone builds, and package identity passed.")


if __name__ == "__main__":
    try:
        with tempfile.TemporaryDirectory(prefix="spc-m5-context-") as directory:
            check(Path(directory))
    except (OSError, ValueError, RuntimeError) as error:
        sys.exit(str(error))
