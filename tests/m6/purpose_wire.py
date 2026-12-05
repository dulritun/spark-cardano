# SPDX-License-Identifier: Apache-2.0
# File: purpose_wire.py
# Abstract: Compare native policy decisions and check rejected purpose tags,
#   credentials, indices and nested constructor arities on serialized scripts.

from pathlib import Path
import tempfile

from mint_context_check import context, constr, decode, evaluate_wire, run
from purpose_ledger import ENTRIES, ROOT

ISSUER = "01" * 28
HEX = "B #" + ISSUER
CREDENTIAL = constr(1, HEX)


def check(work):
    run(work, "gnatmake", "-q", "-gnat2022", "-gnata", "-I" + str(ROOT / "library"),
        "-I" + str(ROOT / "examples/purposes"), ROOT / "tests/m6/native_purpose_driver.adb")
    run(work, work / "native_purpose_driver")
    good = {"rewarding": constr(2, CREDENTIAL), "certifying": constr(3, "I 0", constr(1, CREDENTIAL, constr(1))),
            "voting": constr(4, constr(1, CREDENTIAL)),
            "proposing": constr(5, "I 0", constr(0, "I 1", CREDENTIAL, constr(0, constr(1), "Map []", constr(1))))}
    bad = {"rewarding": [constr(2, constr(1, "B #01")), constr(2, constr(0, HEX)), constr(2)],
           "certifying": [constr(3, "I -1", constr(1, CREDENTIAL, constr(1))), constr(3, "I 0", constr(1)),
                          constr(3, "I 0", constr(46, CREDENTIAL, constr(1)))],
           "voting": [constr(4, constr(2, HEX)), constr(4, constr(1, constr(0, HEX))), constr(4, constr(1))],
           "proposing": [constr(5, "I 0", constr(0, "I 1", CREDENTIAL, constr(0))),
                         constr(5, "I 0", constr(0, "I -1", CREDENTIAL, constr(6))),
                         constr(5, "I -1", constr(0, "I 0", CREDENTIAL, constr(6)))]}
    for target, entry in ENTRIES.items():
        program = run(work, ROOT / "scripts/spc", "build", ROOT / "examples/purposes/purposes.gpr",
                      "--entry", entry, "--target", "plutus-v3-" + target, "--param-bytes", ISSUER).stdout
        script = decode(work, program)
        for i, (kind, purpose) in enumerate(good.items(), 2):
            action = i if target == "multi" else 0

            def wire(info, withdrawals=None):
                data = context("Map []", redeemer="I " + str(action), purpose=info)
                if withdrawals is None:
                    withdrawals = "Map [(" + CREDENTIAL + ", I 0)]"
                # TxInfo's cert list precedes the withdrawals map and interval.
                return data.replace("Map [], List [], Map [],", "Map [], List [], " + withdrawals + ",", 1)

            evaluate_wire(work, script, wire(purpose), target in (kind, "multi"))
            for malformed in bad[kind]:
                evaluate_wire(work, script, wire(malformed), False)
            if target == kind == "rewarding":
                evaluate_wire(work, script, wire(purpose, "Map []"), False)
                duplicate = "Map [(" + CREDENTIAL + ", I 0), (" + CREDENTIAL + ", I 0)]"
                evaluate_wire(work, script, wire(purpose, duplicate), False)
    print("Native purpose decisions and serialized V3 purpose boundary checks passed.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="spc-purpose-wire-") as directory:
        check(Path(directory))
