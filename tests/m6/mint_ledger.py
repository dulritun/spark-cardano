# SPDX-License-Identifier: Apache-2.0
# File: mint_ledger.py
# Abstract: Exercise a parameterized minting policy on Conway ledger contexts
#   with exact own-policy quantities and an independent required signer.

from dataclasses import dataclass, replace, asdict
import json
from pathlib import Path
import shutil
import sys
import tempfile
from types import SimpleNamespace

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tests/m2/oracle"))
from evaluate import KEY_ADDRESS, TX_INPUT, PROFILE_SHA, HISTORY_SHA, checked, evaluate, fixture, run, save

ISSUER = "11" * 28
OTHER = "22" * 28
ASSET_NAME = "535043"


@dataclass(frozen=True)
class Mint:
    redeemer: object = 0
    quantity: int = 1
    name: str = ASSET_NAME
    signers: tuple = (ISSUER,)
    second_asset: bool = False
    other_policy: bool = False


def fixtures():
    mint = Mint()
    burn = Mint(redeemer=1, quantity=-1)
    return [
        ("issuer mints one token", True, mint), ("issuer burns one token", True, burn),
        ("additional required signer", True, replace(mint, signers=(OTHER, ISSUER))),
        ("unrelated policy also mints", True, replace(mint, other_policy=True)),
        ("unrelated policy alongside burn", True, replace(burn, other_policy=True)),
        ("mint without required signer", False, replace(mint, signers=())),
        ("wrong required signer", False, replace(mint, signers=(OTHER,))),
        ("burn without issuer", False, replace(burn, signers=(OTHER,))),
        ("requested mint of two", False, replace(mint, quantity=2)),
        ("requested burn of two", False, replace(burn, quantity=-2)),
        ("burn redeemer with positive quantity", False, replace(mint, redeemer=1)),
        ("mint redeemer with negative quantity", False, replace(burn, redeemer=0)),
        ("wrong token name", False, replace(mint, name="535044")),
        ("another token under same policy", False, replace(mint, second_asset=True)),
        ("cross-policy names cannot satisfy own policy", False,
         replace(mint, name="535044", other_policy=True)),
        ("unsupported action", False, replace(mint, redeemer=2)),
        ("constructor redeemer", False, replace(mint, redeemer={"constructor": 0, "fields": []})),
    ]


def ledger_cases(envelope, work, issuer=ISSUER):
    command = shutil.which("cardano-cli")
    if not command:
        raise RuntimeError("install the pinned Cardano CLI with scripts/m2-setup-oracle")
    cli = Path(command)
    if not checked(cli, "--version").startswith("cardano-cli 11.7.0.0 - "):
        raise ValueError("use the pinned Cardano CLI")
    protocol = fixture(cli.parent, "spc-conway-protocol.json", PROFILE_SHA)
    history = fixture(cli.parent, "spc-conway-era-history.json", HISTORY_SHA)
    policy = checked(cli, "hash", "script", "--script-file", envelope)
    native = save(work / "other.json", {"type": "sig", "keyHash": OTHER})
    other_policy = checked(cli, "hash", "script", "--script-file", native)
    limit = json.loads(protocol.read_bytes())["maxTxExecutionUnits"]
    units = f"({limit['steps']},{limit['memory']})"
    for label, expected, case in fixtures():
        case = replace(case, signers=tuple(issuer if s == ISSUER else s for s in case.signers))
        rd = {"int": case.redeemer} if isinstance(case.redeemer, int) else case.redeemer
        redeemer = save(work / "redeemer.json", rd)
        tokens = [(policy, case.name, case.quantity)]
        if case.second_asset:
            tokens.append((policy, "ff", 1))
        if case.other_policy:
            tokens.append((other_policy, ASSET_NAME, 1))
        mint = "+".join(f"{amount} {p}.{name}" for p, name, amount in tokens)
        value = {"lovelace": 5_000_000}
        output = f"{KEY_ADDRESS}+4800000"
        for p, name, amount in tokens:
            if amount < 0:
                value.setdefault(p, {})[name] = -amount
            else:
                output += f"+{amount} {p}.{name}"
        utxos = save(work / "utxos.json", {TX_INPUT: {"address": KEY_ADDRESS, "value": value}})
        body = work / "unsigned.tx"
        args = [cli, "conway", "transaction", "build-raw", "--tx-in", TX_INPUT, "--tx-out", output,
                "--fee", "200000", "--mint", mint, "--mint-script-file", envelope, "--mint-redeemer-file",
                redeemer, "--mint-execution-units", units, "--protocol-params-file", protocol]
        if case.other_policy:
            args += ["--mint-script-file", native]
        for signer in case.signers:
            args += ["--required-signer-hash", signer]
        checked(*args, "--out-file", body)
        res = run(cli, "conway", "transaction", "calculate-plutus-script-cost", "offline",
                  "--start-time-posix", "1666656000", "--era-history-file", history,
                  "--protocol-params-file", protocol, "--utxo-file", utxos, "--tx-file", body)
        if res.returncode:
            if (not all(s in res.stderr for s in ("ScriptWitnessIndexMint", policy, "PlutusV3",
                                                   f"Protocol version: Version {json.loads(protocol.read_bytes())['protocolVersion']['major']}", "Script evaluation error:"))
                    or "overspending" in res.stderr.lower()):
                raise ValueError(f"{label}: {res.stderr}")
            detail = res.stderr.split("Script evaluation error: ", 1)[1].split("Script base64", 1)[0].strip()
            actual = {"result": "rejected", "reason": "evaluation", "detail": detail}
        else:
            costs = json.loads(res.stdout)
            if len(costs) != 1 or costs[0]["scriptHash"] != policy:
                raise ValueError(f"{label}: unexpected cost result")
            actual = {"result": "accepted", "executionUnits": costs[0]["executionUnits"]}
        yield {"case": label, "expected": "accepted" if expected else "rejected",
               "transaction": asdict(case), "actual": actual}
    wrong = SimpleNamespace(envelope=envelope, purpose="spend", datum={"int": 0},
                            redeemer={"int": 0}, steps=None, memory=None)
    actual = evaluate(wrong, work)
    yield {"case": "spending purpose", "expected": "rejected", "transaction": {"purpose": "spend"},
           "actual": {k: actual[k] for k in ("result", "reason", "detail") if k in actual}}


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="spc-mint-ledger-") as scratch:
        work = Path(scratch)
        envelope = work / "mint.plutus"
        checked(ROOT / "scripts/spc", "build", ROOT / "examples/minting/minting.gpr", "--entry",
                "Issued_Token", "--target", "plutus-v3-minting", "--param-bytes", ISSUER,
                "--param-bytes", ASSET_NAME, "-o", envelope)
        cases = list(ledger_cases(envelope, work))
        for case in cases:
            if case["actual"]["result"] != case["expected"] or case["actual"].get("reason", "evaluation") != "evaluation":
                sys.exit(f"unexpected policy decision: {case}")
        print(f"{len(cases)} offline Conway minting-policy cases passed.")
