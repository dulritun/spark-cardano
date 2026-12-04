# SPDX-License-Identifier: Apache-2.0
# File: frontend.py
# Abstract: Parse a supported Ada function into a typed expression tree.

"""Parse a stand-alone function in the M1 Ada subset into a typed expression tree."""

import re
from dataclasses import dataclass
from typing import Optional, Union


INTEGER_FIRST = -(2**31)
INTEGER_LAST = 2**31 - 1


@dataclass(frozen=True)
class Expr:
    op: str
    type: str
    args: tuple["Expr", ...] = ()
    value: Optional[Union[str, bool, int]] = None


@dataclass(frozen=True)
class Function:
    name: str
    params: tuple[tuple[str, str], ...]
    result_type: str
    locals: tuple[tuple[str, Expr], ...]
    body: Expr


@dataclass(frozen=True)
class Token:
    text: str
    line: int
    column: int


class SourceError(ValueError):
    def __init__(self, token: Token, message: str):
        self.line = token.line
        self.column = token.column
        super().__init__(f"{token.line}:{token.column}: {message}")


_TOKEN = re.compile(
    r"--.*|[ \t]+|[A-Za-z][A-Za-z0-9_]*|[0-9][0-9_]*|:=|/=|<=|>=|\*\*|."
)
_UNSUPPORTED_CHARACTER = re.compile(r"[^\t -~]")
_IDENTIFIER = re.compile(r"[a-z](?:_?[a-z0-9])*")
_DECIMAL = re.compile(r"[0-9]+(?:_[0-9]+)*")
_RESERVED = frozenset("""
    abort abs abstract accept access aliased all and array at begin body case
    constant declare delay delta digits do else elsif end entry exception exit
    for function generic goto if in interface is limited loop mod new not null
    of or others out overriding package parallel pragma private procedure protected
    raise range record rem renames requeue return reverse select separate some
    subtype synchronized tagged task terminate then type until use when while with xor
""".split())
_PREDEFINED = {"boolean", "integer", "true", "false"}
_COMPARISONS = {"=", "/=", "<", "<=", ">", ">="}


def _tokens(source: str):
    lines = source.replace("\r\n", "\n").replace("\r", "\n").split("\n")
    for line, content in enumerate(lines, start=1):
        # Other format effectors can terminate an Ada comment. Check the whole
        # physical line before removing comments, so no Ada code can be hidden.
        invalid = _UNSUPPORTED_CHARACTER.search(content)
        if invalid:
            token = Token(invalid.group(), line, invalid.start() + 1)
            raise SourceError(token, "expected printable ASCII or a tab")
        for match in _TOKEN.finditer(content):
            text = match.group()
            if text.startswith("--") or text[0] in " \t":
                continue
            yield Token(text.lower(), line, match.start() + 1)
    yield Token("<end of file>", len(lines), len(lines[-1]) + 1)


class _Parser:
    def __init__(self, source: str):
        self.tokens = iter(_tokens(source))
        self.token = next(self.tokens)
        self.bindings: dict[str, str] = {}
        self.static_integers: dict[str, int] = {}
        self.name = ""
        self.result_type = ""

    def take(self):
        current = self.token
        self.token = next(self.tokens)
        return current

    def accept(self, text: str):
        if self.token.text == text:
            self.take()
            return True
        return False

    def expect(self, text: str):
        if not self.accept(text):
            raise SourceError(self.token, f"expected '{text}', found '{self.token.text}'")

    def new_name(self):
        token = self.token
        if not _IDENTIFIER.fullmatch(token.text) or token.text in _RESERVED:
            raise SourceError(token, "expected an Ada identifier")
        if token.text in _PREDEFINED:
            raise SourceError(token, f"shadowing predefined name '{token.text}' is unsupported")
        if token.text == self.name or token.text in self.bindings:
            raise SourceError(token, f"duplicate name '{token.text}'")
        return self.take()

    def scalar_type(self):
        if self.token.text not in {"integer", "boolean"}:
            raise SourceError(self.token, "expected type Integer or Boolean")
        return self.take().text

    @staticmethod
    def require_type(expr: Expr, expected: str, at: Token):
        if expr.type != expected:
            raise SourceError(at, f"expected {expected}, found {expr.type}")

    def function(self):
        self.expect("function")
        self.name = self.new_name().text
        params = []
        if self.accept("("):
            while True:
                group = [self.new_name()]
                while self.accept(","):
                    group.append(self.new_name())
                self.expect(":")
                self.accept("in")
                typ = self.scalar_type()
                for name in group:
                    if name.text in self.bindings:
                        raise SourceError(name, f"duplicate name '{name.text}'")
                    self.bindings[name.text] = typ
                    params.append((name.text, typ))
                if not self.accept(";"):
                    break
            self.expect(")")
        self.expect("return")
        self.result_type = self.scalar_type()
        if self.accept("with"):
            self.expect("spark_mode")
        self.expect("is")
        locals_ = []
        while not self.accept("begin"):
            name = self.new_name()
            self.expect(":")
            self.expect("constant")
            typ = self.scalar_type()
            self.expect(":=")
            at = self.token
            expr = self.expression()
            self.require_type(expr, typ, at)
            self.expect(";")
            self.bindings[name.text] = typ
            if typ == "integer" and expr.op == "literal":
                self.static_integers[name.text] = expr.value
            locals_.append((name.text, expr))
        body = self.returning_statement()
        self.expect("end")
        if self.token.text != ";":
            self.expect(self.name)
        self.expect(";")
        if self.token.text != "<end of file>":
            raise SourceError(self.token, "unexpected text after function")
        return Function(self.name, tuple(params), self.result_type, tuple(locals_), body)

    def returning_statement(self):
        if self.accept("return"):
            at = self.token
            expr = self.expression()
            self.require_type(expr, self.result_type, at)
            self.expect(";")
            return expr
        if self.accept("if"):
            at = self.token
            condition = self.expression()
            self.require_type(condition, "boolean", at)
            self.expect("then")
            taken = self.returning_statement()
            self.expect("else")
            alternative = self.returning_statement()
            self.expect("end")
            self.expect("if")
            self.expect(";")
            return Expr("if", self.result_type, (condition, taken, alternative))
        raise SourceError(self.token, "expected a return statement or a returning if statement")

    def expression(self):
        expr = self.relation()
        previous = None
        while self.token.text in {"and", "or", "xor"}:
            at = self.take()
            second = {"and": "then", "or": "else"}.get(at.text)
            if second is None or not self.accept(second):
                raise SourceError(at, f"unsupported logical operator '{at.text}'")
            op = f"{at.text} {second}"
            if previous is not None and op != previous:
                raise SourceError(at, "parentheses required for mixed logical operators")
            previous = op
            right = self.relation()
            self.require_type(expr, "boolean", at)
            self.require_type(right, "boolean", at)
            expr = Expr(op, "boolean", (expr, right))
        return expr

    def relation(self):
        left = self.sum()
        if self.token.text not in _COMPARISONS:
            return left
        at = self.take()
        right = self.sum()
        self.require_type(right, left.type, at)
        if at.text not in {"=", "/="}:
            self.require_type(left, "integer", at)
        return Expr(at.text, "boolean", (left, right))

    def sum(self):
        sign = self.take() if self.token.text in {"-", "+"} else None
        left = self.term(sign)
        while self.token.text in {"+", "-"}:
            at = self.take()
            left = self.arithmetic(at.text, (left, self.term()), at)
        return left

    def term(self, sign=None):
        # Ada's leading sign applies after multiplication. Only an isolated
        # signed decimal can spell Integer'First without a positive intermediate.
        if sign and sign.text == "-" and self.token.text[0].isdigit():
            token = self.take()
            if self.token.text != "*":
                left = self.decimal(token, negative=True)
                sign = None
            else:
                left = self.decimal(token)
        else:
            left = self.factor()
        while self.token.text == "*":
            at = self.take()
            left = self.arithmetic("*", (left, self.factor()), at)
        if self.token.text in {"/", "**", "mod", "rem"}:
            raise SourceError(self.token, f"unsupported operator '{self.token.text}'")
        if sign:
            self.require_type(left, "integer", sign)
            if sign.text == "-":
                left = self.arithmetic("neg", (left,), sign)
        return left

    def arithmetic(self, op: str, args: tuple[Expr, ...], at: Token):
        for arg in args:
            self.require_type(arg, "integer", at)
        if all(arg.op == "literal" for arg in args):
            # Ada static expressions can have wider intermediate values. M1 accepts
            # the static expression only when each intermediate fits its profile.
            if op == "neg":
                value = -args[0].value
            elif op == "+":
                value = args[0].value + args[1].value
            elif op == "-":
                value = args[0].value - args[1].value
            else:
                value = args[0].value * args[1].value
            if not INTEGER_FIRST <= value <= INTEGER_LAST:
                raise SourceError(at, "static arithmetic outside signed 32-bit range")
            return Expr("literal", "integer", value=value)
        return Expr(op, "integer", args)

    def factor(self):
        if self.token.text == "not":
            at = self.take()
            operand = self.primary()
            self.require_type(operand, "boolean", at)
            return Expr("not", "boolean", (operand,))
        return self.primary()

    @staticmethod
    def decimal(token, negative=False):
        if not _DECIMAL.fullmatch(token.text):
            raise SourceError(token, "invalid decimal integer literal")
        digits = token.text.replace("_", "").lstrip("0") or "0"
        if len(digits) <= 10:
            value = int(digits) * (-1 if negative else 1)
            if INTEGER_FIRST <= value <= INTEGER_LAST:
                return Expr("literal", "integer", value=value)
        raise SourceError(token, "integer literal outside signed 32-bit range")

    def primary(self):
        tok = self.token
        if self.accept("("):
            expr = self.expression()
            self.expect(")")
            return expr
        if tok.text in {"true", "false"}:
            self.take()
            return Expr("literal", "boolean", value=tok.text == "true")
        if tok.text[0].isascii() and tok.text[0].isdigit():
            return self.decimal(self.take())
        if _IDENTIFIER.fullmatch(tok.text) and tok.text not in _RESERVED:
            self.take()
            if tok.text not in self.bindings:
                raise SourceError(tok, f"unbound name '{tok.text}'")
            if tok.text in self.static_integers:
                return Expr("literal", "integer", value=self.static_integers[tok.text])
            return Expr("var", self.bindings[tok.text], value=tok.text)
        raise SourceError(tok, "expected a scalar expression")


def parse(source: str) -> Function:
    """Return typed M1 IR, or raise SourceError at the rejected source token."""
    parser = _Parser(source)
    try:
        return parser.function()
    except RecursionError:
        raise SourceError(parser.token, "source nesting exceeds frontend limit") from None
