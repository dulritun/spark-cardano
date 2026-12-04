# SPDX-License-Identifier: Apache-2.0
# File: uplc.py
# Abstract: Translate a type-checked Ada function into textual UPLC.

"""Lower the checked M1 function to a closed textual UPLC 1.0.0 program."""

from __future__ import annotations

from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from frontend import Expr, Function


TRUE = "(con bool True)"
FALSE = "(con bool False)"
OVERFLOW_TAG = "spark-cardano:integer-overflow"


def _builtin(name: str, *arguments: str) -> str:
    return f"[(builtin {name}) {' '.join(arguments)}]"


def _conditional(test: str, yes: str, no: str) -> str:
    # CEK application is strict. Only the selected suspension is forced.
    return f"(force [(force (builtin ifThenElse)) {test} (delay {yes}) (delay {no})])"


def _bind(name: str, value: str, body: str) -> str:
    return f"[(lam {name} {body}) {value}]"


def _checked(value: str) -> str:
    # The lambda evaluates the mathematical result once. Its private binder is
    # disjoint from the numbered parameter and local names emitted by render.
    lower_ok = _builtin("lessThanEqualsInteger", "(con integer -2147483648)", "n")
    upper_ok = _builtin("lessThanEqualsInteger", "n", "(con integer 2147483647)")
    in_range = _conditional(lower_ok, upper_ok, FALSE)
    failure = f'(force [(force (builtin trace)) (con string "{OVERFLOW_TAG}") (delay (error))])'
    return _bind("n", value, _conditional(in_range, "n", failure))


COMPARISONS = {
    "=": "equalsInteger",
    "/=": "equalsInteger",
    "<": "lessThanInteger",
    "<=": "lessThanEqualsInteger",
    ">": "lessThanInteger",
    ">=": "lessThanEqualsInteger",
}


def _comparison(expr: Expr, left: str, right: str) -> str:
    if expr.args[0].type == "boolean":
        # Compare Boolean positions, evaluating each operand exactly once.
        left = _conditional(left, "(con integer 1)", "(con integer 0)")
        right = _conditional(right, "(con integer 1)", "(con integer 0)")
    if expr.op in (">", ">="):
        left, right = right, left
    comparison = _builtin(COMPARISONS[expr.op], left, right)
    if expr.op == "/=":
        return _conditional(comparison, FALSE, TRUE)
    return comparison


def _term(expr: Expr, bindings: dict[str, str]) -> str:
    if expr.op == "var":
        return bindings[expr.value]
    if expr.op == "literal":
        if expr.type == "boolean":
            return TRUE if expr.value else FALSE
        return f"(con integer {expr.value})"

    args = [_term(arg, bindings) for arg in expr.args]
    if expr.op == "if":
        return _conditional(*args)
    if expr.op == "and then":
        return _conditional(args[0], args[1], FALSE)
    if expr.op == "or else":
        return _conditional(args[0], TRUE, args[1])
    if expr.op == "not":
        return _conditional(args[0], FALSE, TRUE)
    if expr.op in COMPARISONS:
        return _comparison(expr, *args)
    if expr.op == "neg":
        return _checked(_builtin("subtractInteger", "(con integer 0)", args[0]))
    if expr.op == "+":
        return _checked(_builtin("addInteger", *args))
    if expr.op == "-":
        return _checked(_builtin("subtractInteger", *args))
    if expr.op == "*":
        return _checked(_builtin("multiplyInteger", *args))
    raise ValueError(f"unknown M1 expression {expr.op!r}")


def render(function: Function) -> str:
    """Emit a function expecting well-typed arguments in the source ranges."""
    bindings = {name: f"v{i}" for i, (name, _) in enumerate(function.params)}
    initializers = []
    for name, expr in function.locals:
        value = _term(expr, bindings)
        target_name = f"v{len(bindings)}"
        bindings[name] = target_name
        initializers.append((target_name, value))

    body = _term(function.body, bindings)
    for name, value in reversed(initializers):
        body = _bind(name, value, body)
    for name, _ in reversed(function.params):
        body = f"(lam {bindings[name]} {body})"
    return f"(program 1.0.0 {body})\n"
