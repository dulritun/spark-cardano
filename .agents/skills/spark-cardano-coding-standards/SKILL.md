---
name: spark-cardano-coding-standards
description: Apply spark-cardano's source file header and licensing conventions, Ada/SPARK coding standards, and GNATdoc guidance when writing or reviewing project code.
---

# spark-cardano coding standards

## Source file headers

Begin each project-owned source file, including tests, examples, scripts, GPR projects, build manifests, and CI workflows, with an unboxed comment header. Put `SPDX-License-Identifier: Apache-2.0` first, then identify the unit, project, or file and give a one- or two-sentence abstract describing its purpose. Leave a blank line after the header. In Ada specs, describe the interface. In bodies, describe the implementation.

```ada
--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Lowering (body)
--  Abstract: Lowers typed IR to UPLC while preserving checked arithmetic and
--    Ada evaluation order.
```

Use `Unit: Name (spec)` for `.ads`, `Unit: Name (body)` for `.adb`, and `Project: Name` for `.gpr`. Place Ada and GPR headers before context clauses. For Python, shell, TOML, and YAML, use `#` comments and `File: basename`. Keep the shebang first and any required encoding declaration in its original position.

Preserve upstream license notices on third-party files. The compiler's additional permission for code embedded in generated validators is recorded in the [project README](../../../README.md#permission-for-generated-validators). Generated artifacts keep their target format.

## Ada subprogram name boxes

Place a three-line comment box immediately above each function or procedure implementation in an Ada body file (`.adb`), including nested subprograms. Leave package specs (`.ads`), forward declarations, and renaming declarations unboxed. Align the box with the `function` or `procedure` keyword. On the middle line, put the subprogram name between `-- ` and ` --`, using the spelling from the implementation. Fill the top and bottom lines with dashes to the same width.

```ada
   ----------------------
   -- Valid_Separators --
   ----------------------
   function Valid_Separators (Text : String) return Boolean is
```

## Ada compiler package names

Name shared compiler packages by their role under `Compiler`, as in `Compiler.Frontend`, `Compiler.IR`, and `Compiler.IR.Validation`. Keep milestone labels such as `M1` in test script names and verification reports. When renaming an Ada unit, update its GNAT filename, callers, and any proof checks that match its fully qualified name.

## Ada API documentation

Use GNATdoc when generating a reference for the compiler's Ada packages. Document public declarations with ordinary documentation comments in the package specs (`.ads`). From the repository root, run the following command with GNATdoc on `PATH`. [GNATdoc user guide](https://docs.adacore.com/live/wave/gnatdoc4/html/gnatdoc-doc/introduction.html)

```sh
gnatdoc -P compiler/ada/ada_compiler.gpr
```

## Extending the standard

When a maintainer adds a convention, record it here under the relevant heading. Include a short example when the exact spelling or layout matters.
