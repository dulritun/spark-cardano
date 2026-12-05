# SPDX-License-Identifier: Apache-2.0
# File: gpr_project.py
# Abstract: Resolve an Ada entry and its source files from a GNAT project.

"""Resolve a standalone M1 entry using the pinned GNAT project tools."""

import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
from dataclasses import dataclass
from uuid import uuid4


@dataclass(frozen=True)
class ProjectEntry:
    source: Path
    unit_name: str
    inputs: tuple[Path, ...]
    specifications: dict[str, list[Path]]
    context_units: tuple[tuple[str, str, Path], ...]


def _source_map(project, work, options, env):
    # Compile only the empty root project's own sources. GPR still evaluates
    # all imports and writes their resolved unit names into its source cache.
    name = "Spc_Metadata_" + uuid4().hex
    root = work / (name.lower() + ".gpr")
    quoted_path = str(project).replace('"', '""')
    root.write_text(
        f'with "{quoted_path}";\nproject {name} is\n'
        '   for Source_Dirs use ();\n'
        '   for Create_Missing_Dirs use "false";\n'
        f'end {name};\n', encoding="utf-8",
    )
    cache = work / "source-info"
    result = subprocess.run(
        ["gprbuild", "-q", "-c", "-u", "-P", str(root),
         "-XGPR_TOOL=gprbuild", f"--autoconf={work / 'metadata.cgpr'}",
         *options, f"--source-info={cache}"],
        env=env, capture_output=True, text=True, errors="replace",
    )
    if result.returncode or not cache.is_file():
        detail = (result.stderr + result.stdout).strip()
        raise ValueError("could not load GPR project\n" + detail)
    # The cache records project, language, part and physical path, followed
    # by optional fields such as U= (unit name) and I= (multi-unit index).
    content = cache.read_text(encoding="utf-8")
    for record in content.split("\n\n"):
        fields = record.splitlines()
        if not fields:
            continue
        if len(fields) < 4 or not Path(fields[3]).is_absolute():
            raise ValueError("invalid GPR source metadata")
        attributes = dict(field.split("=", 1) for field in fields[4:])
        yield fields[1], fields[2], Path(fields[3]), attributes


def _views(project, knowledge, env):
    result = subprocess.run(
        ["gprinspect", "-r", "-c", "--attributes", "--display=json-compact",
         "-XGPR_TOOL=gprbuild", "--db", str(knowledge), "-P", str(project)],
        env=env, capture_output=True, text=True, errors="replace",
    )
    if result.returncode:
        detail = result.stderr.strip()
        if result.stdout:
            messages = json.loads(result.stdout).get("messages", {})
            detail = "\n".join(messages.get("tree", []) + [detail])
        raise ValueError("could not load GPR project\n" + detail)
    return json.loads(result.stdout)["projects"]


def _map_options(project, work, env):
    # Relative build directories can always live in the temporary tree. For
    # absent absolute directories GPR cannot relocate, query source metadata
    # with the externally-built default so GPR leaves those directories alone.
    knowledge = work / "knowledge"
    knowledge.mkdir()
    (knowledge / "metadata.xml").write_text(
        '<gprconfig><configuration><config>for Externally_Built use "true";'
        '</config></configuration></gprconfig>\n', encoding="utf-8",
    )
    build_tree = (work / "tree").resolve()
    options = [f"--root-dir={project.anchor}", f"--relocate-build-tree={build_tree}"]
    output_dirs = {"Object_Dir", "Exec_Dir", "Library_Dir",
                   "Library_Ali_Dir", "Library_Src_Dir"}
    need_external = False
    inputs = {project}
    pending = [project]
    inspected = set()
    while pending:
        current = pending.pop()
        if current in inspected:
            continue
        inspected.add(current)
        for view in _views(current, knowledge, env):
            info = view["project"]
            path = Path(info["file-name"])
            inputs.add(path)
            # Recursive gprinspect lists imports. Extended views are references
            # of the form "<base-path>" followed by the extending view ID.
            for base in view.get("extended", []):
                pending.append(Path(base[1:].removesuffix(">" + info["id"])))
            attrs = {a["name"]: a["value"] for a in view.get("attributes", [])
                     if a["kind"] == "single"}
            for name in ("Source_List_File", "Excluded_Source_List_File"):
                if name in attrs and (path.parent / attrs[name]).is_file():
                    inputs.add(path.parent / attrs[name])
            for name in output_dirs.intersection(attrs):
                directory = Path(attrs[name])
                if directory.is_absolute():
                    if not directory.is_dir():
                        if attrs.get("Externally_Built", "").lower() != "true":
                            raise ValueError(f"could not load GPR project: {path} requires "
                                             f"the absolute {name} directory {directory} to exist")
                        need_external = True
                else:
                    mirror = build_tree / path.parent.relative_to(project.anchor) / directory
                    if not mirror.resolve().is_relative_to(build_tree):
                        raise ValueError(f"could not relocate {name} for {path}: {directory}")
    if need_external:
        options.extend(["--db", str(knowledge)])
    return options, inputs


def resolve_entry(project: Path, entry: str) -> ProjectEntry:
    if project.suffix.lower() != ".gpr":
        raise ValueError("expected a GNAT project file (.gpr)")
    project = project.absolute()
    if not project.is_file():
        raise ValueError(f"could not load GPR project: file does not exist: {project}")
    if not re.fullmatch(r"[A-Za-z](?:_?[A-Za-z0-9])*", entry):
        raise ValueError("M1 entry must be an unqualified Ada function name")
    unit = entry.lower()
    bodies = []
    specifications = {}
    context_units = []
    env = dict(os.environ, LC_ALL="C")
    with tempfile.TemporaryDirectory(prefix="spc-project-") as directory:
        work = Path(directory)
        options, inputs = _map_options(project, work, env)
        for language, part, path, attrs in _source_map(project, work, options, env):
            inputs.add(path)
            name = attrs.get("U", "").lower()
            if language == "ada" and name in ("cardano", "cardano.contexts", "cardano.crypto", "cardano.data", "cardano.transactions"):
                context_units.append((name, part, path))
            if language == "ada" and part == "SPEC" and name and "I" not in attrs:
                specifications.setdefault(name, []).append(path)
            if language != "ada" or name != unit:
                continue
            if part == "SPEC":
                raise ValueError(f"M1 entry '{entry}' has a separate specification: {path}")
            if part != "IMPL" or "I" in attrs:
                raise ValueError(f"M1 entry '{entry}' requires a standalone function body")
            bodies.append(path)
    if not bodies:
        raise ValueError(f"entry '{entry}' not found in project")
    if len(bodies) != 1:
        raise ValueError(f"ambiguous entry '{entry}' in project")
    return ProjectEntry(bodies[0], unit, tuple(sorted(inputs)), specifications, tuple(context_units))
