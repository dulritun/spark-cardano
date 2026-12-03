---
name: spark-cardano-coding-standards
description: Apply spark-cardano's coding conventions when writing or reviewing Ada/SPARK code, or when recording a new project coding standard.
---

# spark-cardano coding standards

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

## Extending the standard

When a maintainer adds a convention, record it here under the relevant heading. Include a short example when the exact spelling or layout matters.
