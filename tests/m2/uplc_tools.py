# SPDX-License-Identifier: Apache-2.0
# File: uplc_tools.py
# Abstract: Run the native tools and apply typed constants to a raw UPLC fixture.

import subprocess


def run(work, *args, source=None, check=True):
    result = subprocess.run(args, cwd=work, input=source, capture_output=True, text=True)
    if check and result.returncode:
        raise RuntimeError(f"{args[0]} exited {result.returncode}\n{result.stdout}{result.stderr}")
    return result


def apply_constants(work, program, *constants, version="1.0.0"):
    arguments = []
    for index, constant in enumerate(constants):
        path = work / f"argument-{index}.uplc"
        path.write_text(f"(program {version} (con {constant}))", encoding="ascii")
        arguments.append(path)
    applied = run(work, "uplc", "apply", program, *arguments, "--of", "textual")
    return run(work, "uplc", "evaluate", "--if", "textual", "--builtin-semantics-variant", "G",
               source=applied.stdout, check=False)
