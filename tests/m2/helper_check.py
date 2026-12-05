# SPDX-License-Identifier: Apache-2.0
# File: helper_check.py
# Abstract: Compare native Ada and compiled calls to pure package expression functions.

from pathlib import Path
import sys
import tempfile

from uplc_tools import apply_constants, run


def check(work):
    (work / "checks.ads").write_text("""package Checks with SPARK_Mode is
   function Step (X : Integer) return Integer is (X + 1);
   function Is_Pair (First, Second : Integer; Fallback : Boolean) return Boolean is
     (First < Second or else Fallback);
   function Ordered (X : Integer; Limit : Integer) return Boolean is
     (Is_Pair (Step (X), Limit, False));
   function Ignore (Unused : Integer) return Boolean is (True);
   function Maximum return Integer is (2_147_483_647);
   function Too_Large return Integer is (Step (Maximum));
end Checks;
""", encoding="ascii")
    source = work / "helper_policy.adb"
    source.write_text("""with Checks; use Checks;
function Helper_Policy (X : Integer; Mode : Integer) return Boolean is
begin
   if Mode = 0 then
      return Checks.Ordered (X, 9);
   else
      return Mode = 1 or else (Mode = 2 and then Ignore (Step (X)))
        or else (Mode = 3 and then Too_Large = X);
   end if;
end Helper_Policy;
""", encoding="ascii")
    driver = work / "native_helpers.adb"
    driver.write_text("""with Ada.Command_Line; use Ada.Command_Line;
with Ada.Text_IO; use Ada.Text_IO;
with Helper_Policy;
procedure Native_Helpers is
begin
   Put_Line (Boolean'Image (Helper_Policy (Integer'Value (Argument (1)),
                                          Integer'Value (Argument (2)))));
exception
   when Constraint_Error => Put_Line ("ERROR");
end Native_Helpers;
""", encoding="ascii")
    run(work, "gnatmake", "-q", "-gnat2022", "-gnata", "-gnato11", driver)
    raw = work / "policy.uplc"
    run(work, "spc", source, "-o", raw)
    for x, mode, expected in ((7, 0, True), (8, 0, False), (2**31 - 1, 0, None),
                              (2**31 - 1, 1, True), (0, 2, True), (2**31 - 1, 2, None),
                              (0, 3, None), (0, 4, False)):
        native = run(work, work / "native_helpers", str(x), str(mode))
        result = apply_constants(work, raw, f"integer {x}", f"integer {mode}")
        if expected is None:
            passed = (native.stdout.strip() == "ERROR" and result.returncode == 1
                      and "The machine terminated because of an error" in result.stderr)
        else:
            passed = (native.stdout.strip() == str(expected).upper() and result.returncode == 0
                      and result.stdout.strip() == f"(con bool {expected})")
        if not passed:
            raise RuntimeError(f"helper call with {x}, {mode}: {native.stdout!r}, {result}")

    output = raw.read_bytes()
    (work / "checks.ads").write_text("""package Checks is
   function Recur (X : Integer) return Integer is (Recur (X));
end Checks;
""", encoding="ascii")
    source.write_text("""with Checks;
function Helper_Policy (X : Integer) return Integer is
begin
   return Checks.Recur (X);
end Helper_Policy;
""", encoding="ascii")
    rejected = run(work, "spc", source, "-o", raw, check=False)
    if not rejected.returncode or "unbound name 'recur'" not in rejected.stderr or raw.read_bytes() != output:
        raise RuntimeError(f"expected recursive helper rejection and output preservation: {rejected.stderr}")


if __name__ == "__main__":
    try:
        with tempfile.TemporaryDirectory(prefix="spc-helpers-") as directory:
            check(Path(directory))
        print("Eight native/UPLC helper cases and the recursion rejection passed.")
    except (OSError, ValueError, RuntimeError) as error:
        sys.exit(str(error))
