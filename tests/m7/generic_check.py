# SPDX-License-Identifier: Apache-2.0
# File: generic_check.py
# Abstract: Verify specialization through project naming exceptions, distinct
#   instances, accepted actuals, and fail-closed diagnostics.

import json
from pathlib import Path
import shutil
import subprocess
import tempfile

from collection_check import ROOT, evaluate_cases, quantities


def check(work):
    example = ROOT / "examples/collections"
    entry = work / "score_range.adb"
    shutil.copyfile(example / entry.name, entry)
    template = work / "model.ads"
    shutil.copyfile(example / "weighted_ranges.ads", template)
    instance = work / "config.ads"
    project = work / "rules.gpr"
    project.write_text("""project Rules is
   for Source_Dirs use (".");
   package Naming is
      for Spec ("Weighted_Ranges") use "model.ads";
      for Spec ("Range_Rules") use "config.ads";
   end Naming;
end Rules;
""")
    output = work / "score.plutus"
    command = [ROOT / "scripts/spc", "build", project, "--entry", "Score_Range",
               "--target", "plutus-v3-spending", "-o", output]

    def instantiate(actuals):
        instance.write_text(f"""with Ada.Numerics.Big_Numbers.Big_Integers;
use Ada.Numerics.Big_Numbers.Big_Integers;
with Weighted_Ranges;
package Range_Rules is new Weighted_Ranges ({actuals});
""")

    instantiate("3, 2")
    subprocess.run(command, check=True)
    reference = output.read_bytes()
    instantiate("-2, 7_000_000_000_000_000_000_000")
    subprocess.run(command, check=True)
    if output.read_bytes() == reference:
        raise ValueError("changed live generic actuals produced identical scripts")
    seed = 7 * 10**21
    result = (seed * -2 - 1) * -2
    evaluate_cases(work, output, [
        ("negative instance weight", quantities(-1, 0), {"int": result}, True),
        ("huge instance seed", quantities(3, 2), {"int": seed}, True),
        ("different instance rejected", quantities(3, 2), {"int": 2}, False),
    ])
    expected = output.read_bytes()
    # The GPR naming exception maps the compiler's template diagnostic to model.ads.
    original = template.read_text()
    template.write_text(original.replace("Accumulator, Item", "Weight, Item")
                        .replace("Accumulator * Weight", "Weight * Weight"))
    failed = subprocess.run(command, capture_output=True, text=True)
    if failed.returncode == 0 or str(template) not in failed.stderr or "shadowing a generic formal" not in failed.stderr:
        raise ValueError(f"expected a located template diagnostic: {failed.stderr}")
    template.write_text(original)
    for actuals in ("1 + 2, 2", "Weight => 3, Seed => 2"):
        instantiate(actuals)
        failed = subprocess.run(command, capture_output=True, text=True)
        if failed.returncode == 0 or str(instance) not in failed.stderr or output.read_bytes() != expected:
            raise ValueError(f"expected a located rejection and preserved output: {failed.stderr}")
    instantiate("3, 2")
    failed = subprocess.run([*command[:-1], template], capture_output=True, text=True)
    if failed.returncode == 0 or template.read_text() != original:
        raise ValueError("compiler overwrote, or accepted, the generic template as output")
    blue = json.loads(subprocess.check_output([ROOT / "scripts/spc", "build", project, "--entry", "Score_Range",
                                                "--target", "cip57"], text=True))
    if not blue["validators"][0]["compiledCode"]:
        raise ValueError("expected blueprint compiled code")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="spc-generic-check-") as directory:
        check(Path(directory))
    print("Generic package specialization and diagnostics passed.")
