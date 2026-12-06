# SPDX-License-Identifier: Apache-2.0
# File: fold_frontend_check.py
# Abstract: Check fold callback resolution, rejection diagnostics, and the
#   evaluation order of seeds, list items and callbacks on the ledger.

from pathlib import Path
import subprocess
import tempfile

from collection_check import evaluate_cases, quantities

ROOT = Path(__file__).resolve().parents[2]
IMPORT = "with Ada.Numerics.Big_Numbers.Big_Integers; use Ada.Numerics.Big_Numbers.Big_Integers;"


def check(work):
    project = work / "fold.gpr"
    project.write_text(f"""project Fold is
   for Source_Dirs use (".", "{ROOT / 'library'}");
   package Naming is
      for Spec ("Reducers") use "operations.ads";
   end Naming;
end Fold;
""")
    spec = work / "operations.ads"
    helpers = """function Shift (X : Big_Integer) return Big_Integer is (10 * X);
   function Step (A, B : Big_Integer) return Big_Integer is (Shift (A) + B);
   function Other (A, B : Big_Integer) return Big_Integer is (A - B);
   function Keep (A, B : Big_Integer) return Big_Integer is (A);
   function Fail (A, B : Big_Integer) return Big_Integer is (A / (B - B));
   function Bad (A : Integer; B : Big_Integer) return Big_Integer is (B);"""

    def write_helpers(extra=""):
        spec.write_text(f"{IMPORT}\npackage Reducers is\n   {extra}{helpers}\nend Reducers;\n")

    source = work / "check_fold.adb"
    output = work / "fold.plutus"
    command = [ROOT / "scripts/spc", "build", project, "--entry", "Check_Fold",
               "--target", "plutus-v3-spending", "-o", output]

    def write_body(callback, visible="", seed="0", expected="Cardano.Data.As_Integer (R)"):
        source.write_text(f"""{IMPORT}
with Cardano.Data;
with Reducers; {visible}
function Check_Fold (D, R : Cardano.Data.Value) return Boolean is
begin
   return Cardano.Data.Fold_Integers (D, {seed}, {callback}) = {expected};
end Check_Fold;
""")

    write_helpers()
    write_body("Reducers.Step'Access")
    subprocess.run(command, cwd=work, check=True)
    reference = output.read_bytes()
    write_helpers("function Ignored return Integer is (1);\n   ")
    write_body("Step'Access", "use Reducers;")
    subprocess.run(command, cwd=work, check=True)
    if output.read_bytes() != reference:
        raise ValueError("the unqualified callback or unused helper changed the script")
    evaluate_cases(work, output, [("transitive helper", quantities(1, 2), {"int": 12}, True)])

    # GNAT accepts a computed access value. The compiler requires one known helper.
    write_body("(if Cardano.Data.Kind (D) = 2 then Reducers.Step'Access else Reducers.Other'Access)")
    result = subprocess.run(command, cwd=work, capture_output=True, text=True)
    if (not result.returncode or "Fold_Integers requires a visible package expression function" not in result.stderr
            or output.read_bytes() != reference):
        raise ValueError(f"expected a static callback diagnostic and preserved output: {result.stderr}")

    # The redeemer contains a runtime seed and an independently supplied result.
    seed = "Cardano.Data.As_Integer (Cardano.Data.Element (R, 0))"
    expected = "Cardano.Data.As_Integer (Cardano.Data.Element (R, 1))"
    write_body("Reducers.Keep'Access", seed=seed, expected=expected)
    subprocess.run(command, cwd=work, check=True)
    evaluate_cases(work, output, [
        ("keep runtime seed", quantities(1, 2), quantities(-19, -19), True),
        ("mismatched runtime seed", quantities(1, 2), quantities(19, 0), False),
        ("unused element still checked", {"list": [{"int": 1}, {"bytes": "01"}]}, quantities(19, 19), False),
    ])
    write_body("Reducers.Fail'Access", seed=seed, expected=expected)
    subprocess.run(command, cwd=work, check=True)
    evaluate_cases(work, output, [
        ("empty skips failing callback", quantities(), quantities(2**96, 2**96), True),
        ("empty still evaluates seed", quantities(), {"list": [{"bytes": "01"}, {"int": 0}]}, False),
        ("first item invokes failing callback", quantities(1), quantities(19, 19), False),
    ])

    # Exercise the compiler's signature check independently of GNAT's legality gate.
    write_body("Reducers.Bad'Access")
    canonical_spec = work / "reducers.ads"
    canonical_spec.write_bytes(spec.read_bytes())
    result = subprocess.run([ROOT / "bin/spark_cardano_ada", source, "--schema-spec", canonical_spec],
                            cwd=work, capture_output=True, text=True)
    if not result.returncode or "Fold_Integers requires a function (Big_Integer, Big_Integer)" not in result.stderr:
        raise ValueError(f"expected a callback-profile diagnostic: {result.stderr}")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="spc-fold-frontend-") as directory:
        check(Path(directory))
    print("Fold callback name resolution, unreachable helpers and rejection diagnostics passed.")
