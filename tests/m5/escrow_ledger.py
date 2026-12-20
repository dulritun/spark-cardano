#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# File: escrow_ledger.py
# Abstract: Exercise the escrow's Plutus V3 spending policy using synthetic
#   Conway transactions and Cardano's offline script evaluator.

import argparse
from dataclasses import asdict, dataclass, replace
import json
from pathlib import Path
import shutil
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tests/m2/oracle"))
from evaluate import HISTORY_SHA, KEY_ADDRESS, PROFILE_SHA, checked, fixture, run, save

START_SECONDS = 1_666_656_000
DEADLINE_SLOT = 60_000_000  # One-second slots in the pinned Preview era history.
DEADLINE_MS = (START_SECONDS + DEADLINE_SLOT) * 1_000
LOCKED_LOVELACE = 10_000_000
FUNDING_LOVELACE = 4_000_000
FEE = 200_000
POLICY = "ab" * 28
SECOND_POLICY = "cd" * 28
TOKEN = "01"
FUNDING_REF = "00" * 32 + "#0"
ESCROW_REFS = ("01" * 32 + "#0", "02" * 32 + "#0")
COLLATERAL_REF = "03" * 32 + "#0"


@dataclass(frozen=True)
class Spend:
    action: int = 0
    recipient: str = "seller"
    signers: tuple = ("buyer",)
    lower: int = None
    upper: int = DEADLINE_SLOT
    payout_lovelace: int = LOCKED_LOVELACE
    locked_tokens: int = 1
    payout_tokens: int = 1
    second_policy_tokens: int = 0
    second_policy_payout: int = 0
    script_inputs: int = 1
    datum: str = "valid"
    malformed_action: bool = False


def cases():
    release = Spend()
    refund = Spend(action=1, recipient="buyer", lower=DEADLINE_SLOT, upper=None)
    return [
        ("10 ADA release", True, replace(release, locked_tokens=0, payout_tokens=0)),
        ("10 ADA refund", True, replace(refund, locked_tokens=0, payout_tokens=0)),
        ("release ending before deadline", True, replace(release, upper=DEADLINE_SLOT - 1)),
        ("release ending exactly at deadline (exclusive)", True, release),
        ("refund starting exactly at deadline (inclusive)", True, refund),
        ("refund starting after deadline", True, replace(refund, lower=DEADLINE_SLOT + 1)),
        ("buyer and seller both listed", True, replace(release, signers=("buyer", "seller"))),
        ("release without a required signer", False, replace(release, signers=())),
        ("release with seller as sole signer", False, replace(release, signers=("seller",))),
        ("refund with seller as sole signer", False, replace(refund, signers=("seller",))),
        ("release with unbounded upper limit", False, replace(release, upper=None)),
        ("refund with unbounded lower limit", False, replace(refund, lower=None)),
        ("release interval crossing deadline", False,
         replace(release, lower=DEADLINE_SLOT - 1, upper=DEADLINE_SLOT + 1)),
        ("refund interval crossing deadline", False,
         replace(refund, lower=DEADLINE_SLOT - 1, upper=DEADLINE_SLOT + 1)),
        ("release redirected to buyer", False, replace(release, recipient="buyer")),
        ("refund redirected to seller", False, replace(refund, recipient="seller")),
        ("seller payout to a staked address", False, replace(release, recipient="staked seller")),
        ("partial ADA payout", False, replace(release, payout_lovelace=LOCKED_LOVELACE - 1_000_000)),
        ("extra ADA in payout", False, replace(release, payout_lovelace=LOCKED_LOVELACE + 1_000_000)),
        ("native token diverted into change", False, replace(release, payout_tokens=0)),
        ("unknown action", False, replace(release, action=2)),
        ("noninteger action", False, replace(release, malformed_action=True)),
        ("missing escrow datum", False, replace(release, datum="missing")),
        ("wrong datum constructor", False, replace(release, datum="wrong constructor")),
        ("missing deadline field", False, replace(release, datum="missing deadline")),
        ("identical buyer and seller", False, replace(refund, datum="same parties")),
        ("truncated seller key hash", False, replace(refund, datum="short seller hash")),
        ("two escrow inputs share a single payout", False, replace(release, script_inputs=2)),
        ("zero deadline", False, replace(refund, datum="zero deadline")),
        ("negative deadline", False, replace(refund, datum="negative deadline")),
        ("buyer hash is not bytes", False, replace(release, datum="integer buyer")),
        ("extra datum field", False, replace(refund, datum="extra field")),
        ("negative action", False, replace(refund, action=-1)),
        ("refund with no required signer", False, replace(refund, signers=())),
        ("release with extreme deadline", True, replace(release, datum="large deadline")),
        ("refund with extreme deadline", False, replace(refund, datum="large deadline")),
        ("second script input on refund", False, replace(refund, script_inputs=2)),
        ("full payout under two policies with the same asset name", True,
         replace(release, second_policy_tokens=2, second_policy_payout=2)),
        ("divert only the second policy in a two-policy payout", False,
         replace(release, second_policy_tokens=2, second_policy_payout=1)),
    ]


def public_identities(cli, directory):
    # Public verification keys from the first two Ed25519 test vectors in RFC 8032.
    public_keys = {
        "buyer": "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a",
        "seller": "3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c",
    }
    addresses = {}
    hashes = {}
    for name, public_key in public_keys.items():
        key_file = save(directory / f"{name}.vkey", {
            "type": "PaymentVerificationKeyShelley_ed25519",
            "description": "Public test vector",
            "cborHex": "5820" + public_key,
        })
        key_args = ["--payment-verification-key-file", key_file]
        hashes[name] = checked(cli, "address", "key-hash", *key_args)
        addresses[name] = checked(cli, "address", "build", *key_args, "--testnet-magic", "2")
        if name == "seller":
            addresses["staked seller"] = checked(cli, "address", "build", *key_args,
                                                 "--stake-key-hash", "44" * 28,
                                                 "--testnet-magic", "2")
    return addresses, hashes


def tx_out(address, lovelace, tokens, second_tokens):
    value = f"{address}+{lovelace}"
    if tokens:
        value += f"+{tokens} {POLICY}.{TOKEN}"
    if second_tokens:
        value += f"+{second_tokens} {SECOND_POLICY}.{TOKEN}"
    return value


def check_spend(cli, envelope, script_address, script_hash, addresses, hashes,
                profile, history, units, directory, spend):
    fields = [{"bytes": hashes["buyer"]}, {"bytes": hashes["seller"]}, {"int": DEADLINE_MS}]
    if spend.datum == "short seller hash":
        fields[1] = {"bytes": hashes["seller"][:-2]}
    elif spend.datum == "same parties":
        fields[1] = fields[0]
    elif spend.datum == "missing deadline":
        fields.pop()
    elif spend.datum == "zero deadline":
        fields[2] = {"int": 0}
    elif spend.datum == "negative deadline":
        fields[2] = {"int": -1}
    elif spend.datum == "large deadline":
        fields[2] = {"int": 2**90}
    elif spend.datum == "integer buyer":
        fields[0] = {"int": 42}
    elif spend.datum == "extra field":
        fields.append({"int": 0})
    datum = {"constructor": int(spend.datum == "wrong constructor"), "fields": fields}
    action = {"constructor": 0, "fields": []} if spend.malformed_action else {"int": spend.action}
    redeemer_file = save(directory / "redeemer.json", action)
    value = {"lovelace": LOCKED_LOVELACE}
    if spend.locked_tokens:
        value[POLICY] = {TOKEN: spend.locked_tokens}
    if spend.second_policy_tokens:
        value[SECOND_POLICY] = {TOKEN: spend.second_policy_tokens}
    escrow_input = {"address": script_address, "value": value}
    if spend.datum != "missing":
        datum_file = save(directory / "datum.json", datum)
        escrow_input["inlineDatum"] = datum
        escrow_input["inlineDatumhash"] = checked(cli, "conway", "transaction", "hash-script-data",
                                                  "--script-data-file", datum_file)

    # A separate key input pays the fee. The escrow input is after it in ledger order.
    utxos = {FUNDING_REF: {"address": KEY_ADDRESS, "value": {"lovelace": FUNDING_LOVELACE}},
             COLLATERAL_REF: {"address": KEY_ADDRESS, "value": {"lovelace": 5_000_000}}}
    build = [cli, "conway", "transaction", "build-raw", "--tx-in", FUNDING_REF,
             "--tx-in-collateral", COLLATERAL_REF]
    for ref in ESCROW_REFS[:spend.script_inputs]:
        utxos[ref] = escrow_input
        build += ["--tx-in", ref, "--tx-in-script-file", envelope]
        if spend.datum != "missing":
            build.append("--tx-in-inline-datum-present")
        build += ["--tx-in-redeemer-file", redeemer_file, "--tx-in-execution-units", units]
    for name in spend.signers:
        build += ["--required-signer-hash", hashes[name]]
    if spend.lower is not None:
        build += ["--invalid-before", str(spend.lower)]
    if spend.upper is not None:
        build += ["--invalid-hereafter", str(spend.upper)]
    change_ada = FUNDING_LOVELACE - FEE + LOCKED_LOVELACE * spend.script_inputs - spend.payout_lovelace
    change_tokens = spend.script_inputs * spend.locked_tokens - spend.payout_tokens
    change_second = spend.script_inputs * spend.second_policy_tokens - spend.second_policy_payout
    tx_file = directory / "unsigned.tx"
    checked(*build, "--tx-out", tx_out(KEY_ADDRESS, change_ada, change_tokens, change_second),
            "--tx-out", tx_out(addresses[spend.recipient], spend.payout_lovelace, spend.payout_tokens,
                               spend.second_policy_payout),
            "--fee", str(FEE), "--protocol-params-file", profile, "--out-file", tx_file)
    result = run(cli, "conway", "transaction", "calculate-plutus-script-cost", "offline",
                 "--start-time-posix", str(START_SECONDS), "--era-history-file", history,
                 "--protocol-params-file", profile, "--utxo-file", save(directory / "utxo.json", utxos),
                 "--tx-file", tx_file)
    if result.returncode:
        expected = ("Plutus script at: ScriptWitnessIndexTxIn ", script_hash,
                    "Script language: PlutusV3",
                    f"Protocol version: Version {json.loads(profile.read_bytes())['protocolVersion']['major']}",
                    "Script evaluation error: ")
        if not all(marker in result.stderr for marker in expected) or "overspending the budget" in result.stderr:
            raise ValueError(result.stderr.strip())
        detail = result.stderr.split("Script evaluation error: ", 1)[1].split("Script base64", 1)[0].strip()
        return {"result": "rejected", "reason": "evaluation", "detail": detail}
    costs = json.loads(result.stdout)
    if len(costs) != spend.script_inputs or any(item["scriptHash"] != script_hash for item in costs):
        raise ValueError("the ledger returned unexpected spending witnesses")
    return {"result": "accepted", "executionUnits": [item["executionUnits"] for item in costs]}


def ledger_cases(envelope, directory, oracle_dir=None):
    cli = oracle_dir / "cardano-cli" if oracle_dir else shutil.which("cardano-cli")
    if not cli:
        raise ValueError("Install cardano-cli using scripts/m2-setup-oracle.")
    cli = Path(cli).absolute()
    if not checked(cli, "--version").startswith("cardano-cli 11.7.0.0 - "):
        raise ValueError("The offline test requires cardano-cli 11.7.0.0.")
    profile = fixture(cli.parent, "spc-conway-protocol.json", PROFILE_SHA)
    history = fixture(cli.parent, "spc-conway-era-history.json", HISTORY_SHA)
    limit = json.loads(profile.read_bytes())["maxTxExecutionUnits"]
    units = f"({limit['steps']},{limit['memory']})"
    if json.loads(envelope.read_bytes()).get("type") != "PlutusScriptV3":
        raise ValueError("Expected a PlutusScriptV3 text envelope.")
    script_hash = checked(cli, "hash", "script", "--script-file", envelope)
    script_address = checked(cli, "address", "build", "--payment-script-file", envelope,
                             "--testnet-magic", "2")
    addresses, hashes = public_identities(cli, directory)
    for name, should_accept, spend in cases():
        actual = check_spend(cli, envelope, script_address, script_hash, addresses, hashes,
                             profile, history, units, directory, spend)
        yield {"case": name, "transaction": asdict(spend),
               "expected": "accepted" if should_accept else "rejected", "actual": actual}


def main():
    parser = argparse.ArgumentParser(description="Exercise native escrow with the offline Conway evaluator.")
    parser.add_argument("envelope", nargs="?", type=Path,
                        help="evaluate an existing script instead of building the example")
    parser.add_argument("--oracle-dir", type=Path, help="directory produced by scripts/m2-setup-oracle")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="spc-escrow-") as temporary:
        directory = Path(temporary)
        envelope = args.envelope or directory / "escrow.plutus"
        if not args.envelope:
            checked("spc", "build", ROOT / "examples/escrow/escrow.gpr", "--entry", "Escrow",
                    "--target", "plutus-v3-spending", "-o", envelope)
        for case in ledger_cases(envelope, directory, args.oracle_dir):
            if case["actual"]["result"] != case["expected"]:
                raise ValueError(f"{case['case']} unexpectedly {case['actual']['result']}")
        print(f"{len(cases())} native escrow ledger cases passed.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError) as error:
        sys.exit(str(error))
