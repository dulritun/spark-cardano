# SPDX-License-Identifier: Apache-2.0
# File: target_check.py
# Abstract: Check the deserialized escrow's behavior for every pair of key
#   hashes and integer deadline when the required signers omit the buyer.

"""A fail-closed symbolic evaluator for the UPLC fragment on this proof path."""

from dataclasses import dataclass
import re


class Inconclusive(ValueError):
    """The certificate cannot be established for this program."""


class ScriptError(Exception):
    """A UPLC error, the only successful outcome for the rejection property."""


class Split(Exception):
    """Explore both Boolean results of an unknown scalar comparison."""


@dataclass(frozen=True)
class Term:
    opening: str
    children: tuple


def parse(text):
    # Classic mode retains the unique identities of binders in Flat UPLC.
    stack = [("", [])]
    for token in re.findall(r"[][()]|[^][()\s]+", text):
        if token in ("(", "["):
            stack.append((token, []))
        elif token in (")", "]"):
            tag, items = stack.pop()
            if not stack or (tag, token) not in (("(", ")"), ("[", "]")):
                raise Inconclusive("invalid UPLC delimiters")
            stack[-1][1].append(Term(tag, tuple(items)))
        else:
            stack[-1][1].append(token)
    if len(stack) != 1 or len(stack[0][1]) != 1:
        raise Inconclusive("expected one closed program")
    program = stack[0][1][0]
    if not (isinstance(program, Term) and program.opening == "(" and
            len(program.children) == 3 and program.children[:2] == ("program", "1.1.0")):
        raise Inconclusive("expected UPLC 1.1.0")
    return program.children[2]


@dataclass(frozen=True)
class Data:
    kind: str
    payload: object


@dataclass(frozen=True)
class Pair:
    first: object
    second: object


def constr(tag, *fields):
    return Data("constr", Pair(tag, tuple(fields)))


@dataclass(frozen=True)
class Unknown:
    """A universally quantified value. Only its declared shape is known."""
    name: str


@dataclass(frozen=True)
class NonBuyerList:
    """Any finite list of 28-byte key hashes which does not contain the buyer."""
    origin: str


def unsigned_context(action):
    buyer = Data("bytes", Unknown("28-byte buyer"))
    seller = Data("bytes", Unknown("28-byte seller"))
    deadline = Data("integer", Unknown("integer deadline"))
    datum = constr(0, buyer, seller, deadline)
    fields = [Unknown(f"TxInfo[{i}]") for i in range(16)]
    fields[8] = Data("list", NonBuyerList("ledger"))
    own_ref = Unknown("spending reference")
    return constr(0, constr(0, *fields), Data("integer", action), constr(1, own_ref, constr(0, datum)))


@dataclass
class Closure:
    parameter: str
    body: Term
    environment: dict


@dataclass
class Delay:
    body: Term
    environment: dict


@dataclass(frozen=True)
class Builtin:
    name: str
    forces: int
    args: tuple = ()


# Only these builtins may be executed by a successful certificate. The bounds
# guard the checker; reaching either bound makes the result inconclusive.
BUILTINS = {
    "ifThenElse": (1, 3), "fstPair": (2, 1), "sndPair": (2, 1),
    "headList": (1, 1), "tailList": (1, 1), "nullList": (1, 1),
    "unConstrData": (0, 1), "unBData": (0, 1), "unIData": (0, 1),
    "unListData": (0, 1), "lengthOfByteString": (0, 1),
    "equalsInteger": (0, 2), "lessThanInteger": (0, 2),
    "lessThanEqualsInteger": (0, 2), "equalsByteString": (0, 2),
}
MAX_COMPARISONS = 12
MAX_STEPS = 20_000


class Evaluator:
    signatures = BUILTINS

    def __init__(self, choices):
        self.choices = iter(choices)
        self.steps = 0
        self.induction = None
        self.used_induction = False

    def choice(self):
        try:
            return next(self.choices)
        except StopIteration:
            raise Split() from None

    def term(self, term, env):
        self.steps += 1
        if self.steps > MAX_STEPS:
            raise Inconclusive("symbolic step limit reached")
        if isinstance(term, str):
            return env[term]
        args = term.children
        if term.opening == "[" and len(args) == 2:
            return self.apply(self.term(args[0], env), self.term(args[1], env))
        if term.opening != "(" or not args:
            raise Inconclusive("unrecognized UPLC application")
        if args[0] == "lam" and len(args) == 3:
            return Closure(args[1], args[2], env)
        if args[0] == "delay" and len(args) == 2:
            return Delay(args[1], env)
        if args[0] == "force" and len(args) == 2:
            value = self.term(args[1], env)
            if isinstance(value, Delay):
                return self.term(value.body, value.environment)
            if isinstance(value, Builtin) and value.forces > 0 and not value.args:
                return Builtin(value.name, value.forces - 1)
            raise Inconclusive("unexpected force")
        if args == ("error",):
            raise ScriptError()
        if args[0] == "builtin" and len(args) == 2 and args[1] in self.signatures:
            return Builtin(args[1], self.signatures[args[1]][0])
        if args[:2] == ("con", "integer") and len(args) == 3:
            return int(args[2])
        if args[:2] == ("con", "bool") and args[2:] in (("True",), ("False",)):
            return args[2] == "True"
        if args == ("con", "unit", Term("(", ())):
            return None
        raise Inconclusive(f"unmodeled UPLC term: {args[:2]}")

    def apply(self, fn, arg):
        if isinstance(fn, Closure):
            if arg == NonBuyerList("ledger"):
                if self.induction is not None:
                    raise Inconclusive("nested signer induction")
                # Prove this same closure returns False (or fails) on *any*
                # non-buyer list, with its captured environment held fixed.
                # The fresh formal distinguishes its tail from captured lists.
                self.induction = fn
                try:
                    result = self.term(fn.body, {**fn.environment, fn.parameter: NonBuyerList("formal")})
                finally:
                    self.induction = None
                if result is not False:
                    raise Inconclusive("signer traversal did not establish rejection")
                return False
            if arg == NonBuyerList("strict tail"):
                prior = self.induction
                if (prior is None or fn.body is not prior.body or fn.parameter != prior.parameter or
                        fn.environment.keys() != prior.environment.keys() or
                        any(value is not prior.environment[key] for key, value in fn.environment.items())):
                    raise Inconclusive("unrecognized recursive signer traversal")
                self.used_induction = True
                return False
            return self.term(fn.body, {**fn.environment, fn.parameter: arg})
        if not isinstance(fn, Builtin) or fn.forces:
            raise Inconclusive("unexpected function or uninstantiated builtin")
        args = fn.args + (arg,)
        if len(args) < self.signatures[fn.name][1]:
            return Builtin(fn.name, 0, args)
        return self.builtin(fn.name, args)

    def builtin(self, name, args):
        value = args[0]
        if name == "ifThenElse" and type(value) is bool:
            return args[1] if value else args[2]
        if name in ("unConstrData", "unBData", "unIData", "unListData"):
            expected = {"unConstrData": "constr", "unBData": "bytes",
                        "unIData": "integer", "unListData": "list"}[name]
            if isinstance(value, Data) and value.kind == expected:
                return value.payload
        if name in ("fstPair", "sndPair") and isinstance(value, Pair):
            return value.first if name == "fstPair" else value.second
        if isinstance(value, NonBuyerList):
            # headList/tailList on an empty list can only fail. Continuing
            # with the nonempty alternative is conservative for safety.
            if name == "nullList":
                return self.choice()
            if name == "headList":
                return Data("bytes", Unknown("28-byte non-buyer"))
            if name == "tailList" and value.origin in ("formal", "strict tail"):
                return NonBuyerList("strict tail")
        if name in ("nullList", "headList", "tailList") and isinstance(value, tuple):
            if name == "nullList":
                return not value
            if not value:
                raise ScriptError()
            return value[0] if name == "headList" else value[1:]
        keys = (Unknown("28-byte buyer"), Unknown("28-byte seller"), Unknown("28-byte non-buyer"))
        if name == "lengthOfByteString" and value in keys:
            return 28
        if name in ("equalsInteger", "lessThanInteger", "lessThanEqualsInteger", "equalsByteString"):
            if name == "equalsByteString":
                if not all(x in keys for x in args):
                    raise Inconclusive("unexpected byte-string operands")
            elif not all(type(x) is int or x == Unknown("integer deadline") for x in args):
                raise Inconclusive("unexpected integer operands")
            left, right = args
            if name == "equalsByteString":
                if {left, right} == {keys[0], keys[2]}:
                    return False
                if left == right == keys[2]:
                    # Two unknown non-buyer list elements can be different.
                    return self.choice()
            if left == right:
                return name != "lessThanInteger"
            if any(isinstance(x, Unknown) for x in args):
                return self.choice()
            if name == "equalsInteger":
                return left == right
            if name == "lessThanInteger":
                return left < right
            return left <= right
        # Opaque TxInfo fields can be passed through strict lambdas. Trying
        # to inspect one invalidates the proof; it never counts as rejection.
        raise Inconclusive(f"unmodeled operand of {name}")


def prove_unsigned_rejection(decoded):
    program = parse(decoded)
    leaves = {}
    for action in (0, 1):
        pending = [()]
        rejected = 0
        induction_checked = False
        while pending:
            choices = pending.pop()
            evaluator = Evaluator(choices)
            try:
                evaluator.apply(evaluator.term(program, {}), unsigned_context(action))
            except Split:
                if len(choices) >= MAX_COMPARISONS:
                    raise Inconclusive("symbolic comparison limit reached")
                pending.extend((choices + (False,), choices + (True,)))
            except ScriptError:
                rejected += 1
                induction_checked |= evaluator.used_induction
            else:
                raise ValueError(f"action {action} can return without an explicitly required signer")
        if not induction_checked:
            raise Inconclusive("expected an inductive check of the signer traversal")
        leaves[("Release", "Refund")[action]] = rejected
    return leaves
