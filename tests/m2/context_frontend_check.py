# SPDX-License-Identifier: Apache-2.0
# File: context_frontend_check.py
# Abstract: Check the spending context formal, query scoping and diagnostics at the public CLI.

from pathlib import Path
import sys
import tempfile

from context_examples import contexts
from uplc_tools import apply_constants, run


def policy(formals, decision, declarations=""):
    return f"""with Cardano.Contexts;
function Query_Policy ({formals}) return Boolean is
{declarations}begin
   return {decision};
end Query_Policy;
"""


def check(work):
    source = work / "query_policy.adb"
    raw = work / "query-policy.uplc"
    parameters = "Key : Cardano.Contexts.Bytes; Action : Integer"
    context = "View : Cardano.Contexts.Spending_Context"
    signature = parameters + "; " + context
    query = "Cardano.Contexts.Signed_By ((View), Key)"
    source.write_text(policy(signature, "Action = 0 or else " + query), encoding="ascii")
    run(work, "spc", source, "-o", raw)
    original = raw.read_bytes()
    valid_context = contexts("33" * 28)["well-formed spending context"][0]
    for action, expected in [(0, True), (1, False)]:
        result = apply_constants(work, raw, "bytestring #" + "22" * 28,
                                 f"integer {action}", f"data ({valid_context})")
        if result.returncode or result.stdout.strip() != f"(con bool {expected})":
            raise RuntimeError(f"unexpected raw spending context result for action {action}: {result}")

    # These are legal Ada. The spending entry permits a single ledger context
    # after datum and redeemer, referenced directly by the ledger queries.
    rejected = [
        (policy(context + "; " + parameters, "True"), "third entry formal"),
        (policy(signature + "; Other : Integer", "True"), "last formal"),
        (policy(parameters + "; View, Other : Cardano.Contexts.Spending_Context", "True"),
         "third entry formal"),
        (policy(signature, "True", "   Other : constant Cardano.Contexts.Spending_Context := View;\n"),
         "only allowed as the third entry formal"),
        (policy(signature, "Cardano.Contexts.Signed_By ((if Action = 0 then View else View), Key)"),
         "expected the entry's Spending_Context"),
    ]
    for body, expected in rejected:
        source.write_text(body, encoding="ascii")
        result = run(work, "spc", source, "-o", raw, check=False)
        if not result.returncode or expected not in result.stderr or raw.read_bytes() != original:
            raise RuntimeError(f"expected diagnostic {expected!r} and preserved output: {result.stderr}")

    # Both ways to name the ledger hash subtype must enforce its width even
    # when short-circuit evaluation skips the call that also consumes the key.
    schema = work / "query_types.ads"
    schema_parameters = signature.replace("Cardano.Contexts.Bytes", "Query_Types.Hash")
    source.write_text("with Query_Types;\n" + policy(schema_parameters, "Action = 0 or else " + query),
                      encoding="ascii")
    for declaration in ["Cardano.Contexts.Key_Hash", "Cardano.Contexts.Bytes (1 .. 28)"]:
        schema.write_text(f"""with Cardano.Contexts;
package Query_Types is
   subtype Hash is {declaration};
end Query_Types;
""", encoding="ascii")
        run(work, "spc", source, "-o", raw)
        result = apply_constants(work, raw, "bytestring #ab", "integer 0", f"data ({valid_context})")
        if result.returncode != 1 or "The machine terminated because of an error" not in result.stderr:
            raise RuntimeError(f"fixed hash subtype {declaration} accepted a short actual: {result}")

    time_parameters = "Deadline : Cardano.Contexts.POSIX_Time; Action : Integer; " + context
    source.write_text(policy(time_parameters, "Cardano.Contexts.At_Or_After (View, Deadline)"),
                      encoding="ascii")
    run(work, "spc", source, "-o", raw)
    result = apply_constants(work, raw, f"integer {2**100}", "integer 0", f"data ({valid_context})")
    if result.returncode or result.stdout.strip() != "(con bool False)":
        raise RuntimeError(f"unbounded interval or wide POSIX_Time was miscompiled: {result}")


if __name__ == "__main__":
    try:
        with tempfile.TemporaryDirectory(prefix="spc-spending-context-") as directory:
            check(Path(directory))
        print("Spending context formal, qualified query and rejected source checks passed.")
    except (OSError, ValueError, RuntimeError) as error:
        sys.exit(str(error))
