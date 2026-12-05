# SPDX-License-Identifier: Apache-2.0
# File: settlement_check.py
# Abstract: Prove necessary payout and time conditions on the decoded escrow by
#   symbolic execution and structural induction over finite ledger lists.

"""Reject every potential successful execution in each policy counterexample domain."""

from dataclasses import dataclass

from target_check import (BUILTINS, Closure, Data, Evaluator, Inconclusive,
                          Pair, ScriptError, Split, Term, Unknown, constr, parse)


class SettlementViolation(ValueError):
    """A returning forbidden path or a true result from a rejection-only walker."""

    def __init__(self, action, fault, reason):
        self.action = action
        self.fault = fault
        self.reason = reason
        super().__init__(f"escrow action {action}: {fault}: {reason}")


@dataclass(eq=False)
class SymbolicInteger:
    """An arbitrary integer. Only these ledger-implied relations are known."""
    nonnegative: bool = False
    deadline_order: object = None   # -1, 0 or 1 for an endpoint relative to deadline


@dataclass(eq=False)
class FixedBytes:
    width: int


@dataclass(eq=False)
class CanonicalValue:
    """Any canonical ledger Value, including all policy IDs, token names and amounts."""
    differs_from: object = None


@dataclass(eq=False)
class SymbolicAddress:
    """An arbitrary ledger address, possibly required to differ from an enterprise address."""
    excluded: object = None


@dataclass
class SymbolicBound:
    side: str


@dataclass(eq=False)
class InductionFrame:
    function: Closure
    false_only: bool
    contains_other_script: bool


@dataclass
class ListVariable:
    kind: str
    # Set only on a strictly smaller suffix introduced by the current induction.
    owner: object = None
    contains_other_script: bool = False


@dataclass
class Cons:
    head: object
    tail: ListVariable


def same_closure(left, right):
    return (left.body is right.body and left.parameter == right.parameter and
            left.environment.keys() == right.environment.keys() and
            all(a is right.environment[k] for k, a in left.environment.items()))


def recursive_walker(fn):
    # Recognize the inner closure returned by self-application (f f). This
    # selects candidates for induction; the actual body and every result are
    # still checked. A different function cannot inherit the hypothesis.
    for name, captured in fn.environment.items():
        if (isinstance(captured, Closure) and captured.parameter == name and
                isinstance(captured.body, Term) and captured.body.opening == "(" and
                len(captured.body.children) == 3 and
                captured.body.children[:2] == ("lam", fn.parameter) and
                captured.body.children[2] is fn.body):
            return True
    return False


def enterprise(key):
    return constr(0, constr(0, Data("bytes", key)), constr(1))


class SettlementEvaluator(Evaluator):
    signatures = {**BUILTINS, "equalsData": (0, 2), "mkNilData": (0, 1),
                  "mkCons": (1, 2), "constrData": (0, 2), "bData": (0, 1),
                  "unMapData": (0, 1)}

    def __init__(self, choices, action, fault):
        super().__init__(choices)
        self.action = action
        self.fault = fault
        self.buyer, self.seller = FixedBytes(28), FixedBytes(28)
        if fault == "sameParties":
            self.seller = self.buyer
        self.deadline = SymbolicInteger()
        self.value = CanonicalValue()
        self.reference = self.make_reference()
        self.other_refs = []
        self.visited_tails = set()
        self.active_frames = []

    @staticmethod
    def make_reference():
        return constr(0, Data("bytes", FixedBytes(32)), Data("integer", SymbolicInteger(nonnegative=True)))

    def script_context(self):
        fields = [Unknown(f"TxInfo[{i}]") for i in range(16)]
        if self.fault in ("payout", "otherScript", "deadline"):
            fields[0] = Data("list", ListVariable("inputs", contains_other_script=self.fault == "otherScript"))
            fields[2] = Data("list", ListVariable("outputs"))
        fields[7] = constr(0, SymbolicBound("lower"), SymbolicBound("upper"))
        fields[8] = Data("list", ListVariable("signers"))
        datum = constr(0, Data("bytes", self.buyer), Data("bytes", self.seller),
                       Data("integer", self.deadline))
        return constr(0, constr(0, *fields), Data("integer", self.action),
                      constr(1, self.reference, constr(0, datum)))

    def term(self, term, env):
        if isinstance(term, Term) and term.opening == "(" and term.children[:2] == ("con", "data"):
            # The pinned decoder spells a nullary constructor as (Constr k []).
            literal, = term.children[2:]
            if (literal.opening == "(" and len(literal.children) == 3 and
                    literal.children[0] == "Constr" and literal.children[2] == Term("[", ())):
                return constr(int(literal.children[1]))
            raise Inconclusive("unsupported data literal")
        return super().term(term, env)

    def element(self, kind, designated_script=False):
        if kind == "signers":
            return Data("bytes", FixedBytes(28))
        if kind == "outputs":
            recipient = self.seller if self.action == 0 else self.buyer
            # The negation of an exact payout is (wrong address OR wrong
            # full Value) at each output. The other component stays arbitrary.
            if self.fault != "payout":
                destination, amount = SymbolicAddress(), CanonicalValue()
            elif self.choice():
                destination, amount = SymbolicAddress(recipient), CanonicalValue()
            else:
                destination, amount = SymbolicAddress(), CanonicalValue(differs_from=self.value)
            return constr(0, destination, amount, Unknown("datum"), Unknown("script"))
        if kind == "inputs":
            if not designated_script and self.choice():
                ref, value = self.reference, self.value
            else:
                ref, value = self.make_reference(), CanonicalValue()
                self.other_refs.append(ref)
            # Either payment credential and any delegation part can appear.
            addr = constr(0, constr(int(designated_script or self.choice()), Data("bytes", FixedBytes(28))), Unknown("stake"))
            return constr(0, ref, constr(0, addr, value, Unknown("datum"), Unknown("script")))
        raise Inconclusive("unknown list domain")

    def apply(self, fn, arg):
        if isinstance(fn, Closure) and isinstance(arg, ListVariable) and recursive_walker(fn):
            if (arg.owner is not None and arg.owner in self.active_frames and
                    arg.contains_other_script == arg.owner.contains_other_script and
                    same_closure(fn, arg.owner.function)):
                self.visited_tails.add(arg.kind)
                return False if arg.owner.false_only else self.choice()
            # A false-only summary is a proof obligation checked against the
            # actual lambda. Other walker calls must establish Boolean range.
            false_only = (arg.contains_other_script or
                          (self.fault == "payout" and
                           (arg.kind == "outputs" or (arg.kind == "inputs" and arg.owner is None))))
            frame = InductionFrame(fn, false_only, arg.contains_other_script)
            if arg.contains_other_script or self.choice():
                # Every list with a second script has a designated such head
                # or a strict suffix which still contains a designated head.
                designated = arg.contains_other_script and self.choice()
                tail = ListVariable(arg.kind, frame, arg.contains_other_script and not designated)
                items = Cons(self.element(arg.kind, designated), tail)
            else:
                items = ()
            self.active_frames.append(frame)
            try:
                result = self.term(fn.body, {**fn.environment, fn.parameter: items})
            finally:
                self.active_frames.pop()
            if type(result) is not bool:
                raise Inconclusive(f"{arg.kind} walker returned an unmodeled result type")
            if false_only and result:
                raise SettlementViolation(self.action, self.fault, f"{arg.kind} walker returned true")
            return result
        return super().apply(fn, arg)

    def bound(self, side):
        # For an invalid release, finite upper is greater than deadline, or
        # equal and closed. For an invalid refund, finite lower is smaller.
        # Either infinite endpoint on the checked side is rejected by policy.
        if self.choice():
            return constr(0, constr(2 if self.choice() else 0), constr(int(self.choice())))
        closed = self.choice()
        checked_side = ("upper", "lower")[self.action]
        if self.fault == "deadline" and side == checked_side:
            if self.action == 0:
                order = 0 if closed and self.choice() else 1
            else:
                order = -1
        else:
            order = 0 if self.choice() else (-1 if self.choice() else 1)
        return constr(0, constr(1, Data("integer", SymbolicInteger(deadline_order=order))),
                      constr(int(closed)))

    def data_equal(self, left, right):
        if left is right:
            return True
        if isinstance(right, SymbolicAddress):
            left, right = right, left
        if isinstance(left, SymbolicAddress):
            if left.excluded is not None and right == enterprise(left.excluded):
                return False
            return self.choice()
        if isinstance(left, CanonicalValue) and isinstance(right, CanonicalValue):
            if left.differs_from is right or right.differs_from is left:
                return False
            return self.choice()
        if (left is self.reference and any(right is ref for ref in self.other_refs) or
                right is self.reference and any(left is ref for ref in self.other_refs)):
            return False
        if isinstance(left, Data) and isinstance(right, Data):
            if left.kind != right.kind:
                return False
            if left.kind == "constr":
                a, b = left.payload, right.payload
                if a.first != b.first or len(a.second) != len(b.second):
                    return False
                return all(self.data_equal(x, y) for x, y in zip(a.second, b.second))
            if left.kind == "bytes":
                return self.byte_equal(left.payload, right.payload)
            if left.kind == "integer":
                return self.integer_test("equalsInteger", left.payload, right.payload)
        raise Inconclusive("unmodeled data equality")

    def byte_equal(self, left, right):
        if not isinstance(left, FixedBytes) or not isinstance(right, FixedBytes):
            raise Inconclusive("unexpected byte-string equality operand")
        return left.width == right.width and (left is right or self.choice())

    def integer_test(self, name, left, right):
        if not all(type(x) is int or isinstance(x, SymbolicInteger) for x in (left, right)):
            raise Inconclusive("unexpected integer comparison operand")
        if left is right:
            order = 0
        elif type(left) is int and type(right) is int:
            order = (left > right) - (left < right)
        elif self.fault == "nonpositiveDeadline" and ((left is self.deadline and right == 0) or
                                                      (right is self.deadline and left == 0)):
            sign = 0 if self.choice() else -1
            order = sign if left is self.deadline else -sign
        elif isinstance(left, SymbolicInteger) and right is self.deadline and left.deadline_order is not None:
            order = left.deadline_order
        elif isinstance(right, SymbolicInteger) and left is self.deadline and right.deadline_order is not None:
            order = -right.deadline_order
        elif name == "lessThanEqualsInteger" and left == 0 and isinstance(right, SymbolicInteger) and right.nonnegative:
            return True
        else:
            return self.choice()
        return {"equalsInteger": order == 0, "lessThanInteger": order < 0,
                "lessThanEqualsInteger": order <= 0}[name]

    def builtin(self, name, args):
        value = args[0]
        if name == "unConstrData" and isinstance(value, SymbolicBound):
            return self.bound(value.side).payload
        if name == "headList" and isinstance(value, ListVariable):
            # A direct projection of an empty list always errors. Otherwise
            # its head may be any element admitted by the list domain. Losing
            # aliasing with a separately traversed copy is an overapproximation.
            if not value.contains_other_script and self.choice():
                raise ScriptError()
            return self.element(value.kind)
        if name == "headList" and isinstance(value, Cons):
            return value.head
        if name == "tailList" and isinstance(value, Cons):
            return value.tail
        if name == "nullList" and isinstance(value, Cons):
            return False
        if name == "lengthOfByteString" and isinstance(value, FixedBytes):
            return value.width
        if name == "equalsByteString":
            return self.byte_equal(*args)
        if name in ("equalsInteger", "lessThanInteger", "lessThanEqualsInteger"):
            return self.integer_test(name, *args)
        if name == "equalsData":
            return self.data_equal(*args)
        if name == "unMapData" and isinstance(value, CanonicalValue):
            return Unknown("map entries")
        if name == "mkNilData" and value is None:
            return ()
        if name == "mkCons" and isinstance(value, Data) and isinstance(args[1], tuple):
            return (value,) + args[1]
        if name == "bData" and isinstance(value, FixedBytes):
            return Data("bytes", value)
        if name == "constrData" and type(value) is int and isinstance(args[1], tuple):
            return constr(value, *args[1])
        return super().builtin(name, args)


SETTLEMENT_FAULTS = ("sameParties", "nonpositiveDeadline", "deadline", "payout", "otherScript")


def prove_case(program, action, fault):
    """Explore every comparison and induction branch for one counterexample domain."""
    if action not in (0, 1) or fault not in SETTLEMENT_FAULTS:
        raise ValueError("unknown escrow action or proof obligation")
    pending = [()]
    tails = set()
    rejected = 0
    while pending:
        choices = pending.pop()
        evaluator = SettlementEvaluator(choices, action, fault)
        try:
            evaluator.apply(evaluator.term(program, {}), evaluator.script_context())
        except Split:
            if len(choices) >= 50:
                raise Inconclusive("settlement symbolic path limit reached")
            pending.extend([choices + (False,), choices + (True,)])
        except ScriptError:
            rejected += 1
            tails.update(evaluator.visited_tails)
        else:
            raise SettlementViolation(action, fault, "script returned in forbidden domain")
    required = {"payout": {"signers", "inputs", "outputs"}, "otherScript": {"signers", "inputs"},
                "deadline": {"signers"}}.get(fault, set())
    if not required <= tails:
        raise Inconclusive(f"missing list induction for action {action} {fault}: {required-tails}")
    return rejected


def check_mutation(program, action, fault, reason):
    """Return evidence only for the named symbolic policy violation.

    Inconclusive results (including checker limits and missing inductions)
    propagate. The caller independently confirms the concrete CEK witness.
    """
    try:
        prove_case(program, action, fault)
    except SettlementViolation as violation:
        if (violation.action, violation.fault, violation.reason) != (action, fault, reason):
            raise ValueError(f"unexpected settlement mutation result: {violation}") from violation
        return {"action": ("Release", "Refund")[action], "property": fault, "symbolicResult": reason}
    raise ValueError(f"settlement proof accepted mutation for action {action} {fault}")


def prove_settlement(decoded):
    program = parse(decoded)
    return {name: {fault: prove_case(program, action, fault) for fault in SETTLEMENT_FAULTS}
            for action, name in enumerate(("Release", "Refund"))}
