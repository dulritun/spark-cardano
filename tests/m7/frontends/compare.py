#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# File: compare.py
# Abstract: Compare GNAT legality, exact Libadalang declaration lookup, and
#   SPARK for Cardano compilation on the same archived source corpus.

import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]


def run(args, cwd, check=True):
    return subprocess.run(args, cwd=cwd, capture_output=True, text=True, check=check)


def position(path, fragment, name):
    (line, text), = [(n, text) for n, text in enumerate(path.read_text().splitlines(), 1)
                    if fragment in text]
    return line, text.index(fragment) + fragment.index(name) + 1


def main(revision, probe):
    sha = run(["git", "rev-parse", "--verify", revision + "^{commit}"], REPO).stdout.strip()
    fixtures = "frontend-comparison"
    cases = [
        ("payment_matches", "tests/m2/contracts.gpr", "tests/m2/fixtures", "Datum.Amount_Lovelace",
         "Amount_Lovelace", "payment_types.ads", "Amount_Lovelace :", "plutus-v3-spending", True),
        ("escrow_data_matches", "tests/m2/contracts.gpr", "tests/m2/fixtures", "Is_Positive (D.Deadline)",
         "Is_Positive", "escrow_data_types.ads", "function Is_Positive", "plutus-v3-spending", True),
        ("order_quantities", "examples/collections/collections.gpr", "examples/collections", "Quantity_Rules.Combine",
         "Combine", "quantity_rules.ads", "function Combine", "plutus-v3-spending", True),
        ("overloaded", fixtures+"/semantics.gpr", fixtures, "Choice.Adjust", "Adjust",
         "choice.ads", "function Adjust (X : Integer)", "uplc", False),
        ("qualified", fixtures+"/semantics.gpr", fixtures, "Other.Adjust", "Adjust",
         "other.ads", "function Adjust (X : Integer)", "uplc", False),
        ("absent", fixtures+"/semantics.gpr", fixtures, "Other.Missing", "Missing",
         None, None, "uplc", False),
    ]
    with tempfile.TemporaryDirectory(prefix="spc-frontends-") as tmp:
        work = Path(tmp)
        src = work / "source"
        src.mkdir()
        run(["git", "archive", "-o", work / "source.tar", sha], REPO)
        run(["tar", "-xf", work / "source.tar"], src)
        shutil.copytree(HERE / "fixtures", src / fixtures)
        results = []
        for entry, gpr, folder, expr, name, spec, decl, target, supported in cases:
            project = src / gpr
            unit = src / folder / (entry + ".adb")
            legal = run(["gprbuild", "-q", "-p", "-c", "-u", "-P", project, unit.name,
                         "-cargs:Ada", "-gnat2022", "-gnatc"], src, False)
            assert (legal.returncode == 0) == bool(spec), (entry, legal.stdout, legal.stderr)
            line, col = position(unit, expr, name)
            resolved = run([probe, project, unit, str(line), str(col)], src)
            binding = resolved.stdout.strip()
            expected = "unresolved"
            if spec:
                where, _ = position(src / folder / spec, decl, decl)
                expected = f"{spec}:{where}"
            assert binding == expected, (entry, binding, expected)
            out = work / (entry + ".output")
            built = run([src/"scripts/spc", "build", project, "--entry", entry, "--target", target,
                         "-o", out], src, False)
            assert (built.returncode == 0) == supported and out.exists() == supported, (
                entry, built.stderr, built.stdout)
            results.append(dict(entry=entry, target=target, gnatLegal=legal.returncode == 0,
                                preciseDeclaration=binding, spcCompiled=supported,
                                outputSha256=hashlib.sha256(out.read_bytes()).hexdigest() if supported else None,
                                diagnostic=built.stderr.strip().replace(str(src)+"/", "") if not supported else None))
    return dict(candidate=sha, libadalang="26.0.0", gnat=run(["gnatmake", "--version"], REPO).stdout.splitlines()[0],
                cases=results)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    if not __debug__:
        raise SystemExit("Run this comparison with Python assertions enabled.")
    parser.add_argument("revision")
    parser.add_argument("--probe", type=Path, default=HERE / "obj/resolve_name")
    args = parser.parse_args()
    print(json.dumps(main(args.revision, args.probe.resolve()), indent=2))
