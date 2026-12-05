# SPDX-License-Identifier: Apache-2.0
# File: purpose_ledger.py
# Abstract: Evaluate all six Conway script purposes using real Cardano CLI
#   transactions and its pinned ledger interpreter, without submitting them.

import json
from pathlib import Path
import shutil
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tests/m2/oracle"))
from evaluate import HISTORY_SHA, KEY_ADDRESS, PROFILE_SHA, TX_INPUT, checked, fixture, run, save

ISSUER = "11" * 28
PURPOSES = ("minting", "spending", "rewarding", "certifying", "voting", "proposing")
ENTRIES = {"rewarding": "Approve_Withdrawal", "certifying": "Approve_Certificate",
           "voting": "Approve_Vote", "proposing": "Approve_Proposal", "multi": "Approve_Multiple"}


WITNESSES = {"mint": "Mint", "spend": "TxIn", "withdraw": "Withdrawal", "certify": "Certificate",
             "vote": "Voting", "propose": "Proposing"}
ROLES = {"minting": "mint", "spending": "spend", "rewarding": "withdraw",
         "certifying": "certify", "voting": "vote", "proposing": "propose"}
INPUT_LOVELACE = 200_000_000_000
FEE = 200_000
OUTPUT_LOVELACE = INPUT_LOVELACE - FEE


def choice(tx, field, default, alternative):
    value = tx.get(field, default)
    if value not in (default, alternative):
        raise ValueError(f"{field} must be '{default}' or '{alternative}'")
    return value


def script_args(cli, work, role, envelope, script_hash, tx, tx_input):
    # Return the witness arguments and the matching change output.
    if role == "mint":
        asset = "1 " + script_hash + ".01"
        return ["--mint", asset, "--mint-script-file", envelope], "mint", f"{OUTPUT_LOVELACE}+{asset}"
    if role == "spend":
        tx_input["address"] = checked(cli, "address", "build", "--payment-script-file", envelope,
                                      "--testnet-magic", "2")
        return ["--tx-in-script-file", envelope], "tx-in", str(OUTPUT_LOVELACE)
    if role == "withdraw":
        amount = tx.get("amount", 0)
        if type(amount) is not int or not 0 <= amount <= 2**64 - 1 - OUTPUT_LOVELACE:
            raise ValueError("withdrawal amount must be nonnegative integer lovelace and fit the change output")
        account = checked(cli, "conway", "stake-address", "build", "--stake-script-file", envelope,
                          "--testnet-magic", "2")
        args = ["--withdrawal", f"{account}+{amount}", "--withdrawal-script-file", envelope]
        return args, "withdrawal", str(OUTPUT_LOVELACE + amount)
    if role == "certify":
        cert = work / "stake.cert"
        register = choice(tx, "certificate", "deregister", "register") == "register"
        command = "registration-certificate" if register else "deregistration-certificate"
        deposit = 2_000_000
        checked(cli, "conway", "stake-address", command, "--stake-script-file", envelope,
                "--key-reg-deposit-amt", str(deposit), "--out-file", cert)
        balance = OUTPUT_LOVELACE - deposit if register else OUTPUT_LOVELACE + deposit
        return ["--certificate-file", cert, "--certificate-script-file", envelope], "certificate", str(balance)
    if role == "vote":
        vote = work / "vote"
        voter = choice(tx, "voter", "drep", "committee")
        credential = "--cc-hot-script-hash" if voter == "committee" else "--drep-script-hash"
        checked(cli, "conway", "governance", "vote", "create", "--yes", "--governance-action-tx-id",
                "03" * 32, "--governance-action-index", "0", credential, script_hash, "--out-file", vote)
        return ["--vote-file", vote, "--vote-script-file", envelope], "vote", str(OUTPUT_LOVELACE)
    if role != "propose":
        raise ValueError(f"unknown ledger purpose {role!r}")
    proposal = work / "proposal"
    deposit = 100_000_000_000
    common = ["--testnet", "--governance-action-deposit", str(deposit), "--anchor-url",
              "https://example.invalid/action", "--anchor-data-hash", "04" * 32,
              "--deposit-return-stake-key-hash", ISSUER, "--constitution-script-hash", script_hash,
              "--out-file", proposal]
    if choice(tx, "proposal", "parameters", "treasury") == "treasury":
        checked(cli, "conway", "governance", "action", "create-treasury-withdrawal",
                "--funds-receiving-stake-key-hash", ISSUER, "--transfer", "1", *common)
    else:
        checked(cli, "conway", "governance", "action", "create-protocol-parameters-update",
                "--min-fee-linear", "45", *common)
    return ["--proposal-file", proposal, "--proposal-script-file", envelope], "proposal", str(OUTPUT_LOVELACE - deposit)


class PurposeEvaluator:
    def __init__(self, envelope):
        self.envelope = envelope
        if json.loads(envelope.read_bytes()).get("type") != "PlutusScriptV3":
            raise ValueError("expected a PlutusScriptV3 text envelope")
        self.cli = Path(shutil.which("cardano-cli") or "")
        if not self.cli.is_file() or not checked(self.cli, "--version").startswith("cardano-cli 11.7.0.0 - "):
            raise ValueError("install the pinned Cardano CLI with scripts/m2-setup-oracle")
        self.protocol = fixture(self.cli.parent, "spc-conway-protocol.json", PROFILE_SHA)
        self.history = fixture(self.cli.parent, "spc-conway-era-history.json", HISTORY_SHA)
        self.script_hash = checked(self.cli, "hash", "script", "--script-file", envelope)
        self.limits = json.loads(self.protocol.read_bytes())["maxTxExecutionUnits"]

    def evaluate(self, role, tx, work):
        tx_input = {"address": KEY_ADDRESS, "value": {"lovelace": INPUT_LOVELACE}}
        args, witness, output = script_args(self.cli, work, role, self.envelope, self.script_hash, tx, tx_input)
        required = []
        signers = tx.get("signers", ())
        if not isinstance(signers, (list, tuple)):
            raise ValueError("signers must be a sequence of 28-byte verification key hashes")
        for signer in signers:
            if (not isinstance(signer, str) or len(signer) != 56
                    or any(c not in "0123456789abcdefABCDEF" for c in signer)):
                raise ValueError("each required signer must be a 28-byte hexadecimal verification key hash")
            required.extend(["--required-signer-hash", signer])
        redeemer = save(work / "redeemer.json", tx["redeemer"])
        units = f"({self.limits['steps']},{self.limits['memory']})"
        body = work / "unsigned.tx"
        checked(self.cli, "conway", "transaction", "build-raw", "--tx-in", TX_INPUT, *args,
                f"--{witness}-redeemer-file", redeemer, f"--{witness}-execution-units", units, *required,
                "--tx-out", f"{KEY_ADDRESS}+{output}", "--fee", str(FEE),
                "--protocol-params-file", self.protocol, "--out-file", body)
        utxo = save(work / "utxo.json", {TX_INPUT: tx_input})
        result = run(self.cli, "conway", "transaction", "calculate-plutus-script-cost", "offline",
                     "--start-time-posix", "1666656000", "--era-history-file", self.history,
                     "--protocol-params-file", self.protocol, "--utxo-file", utxo, "--tx-file", body)
        if result.returncode:
            prefix = f'Plutus script at: ScriptWitnessIndex{WITNESSES[role]} 0 with hash: Just "{self.script_hash}"'
            diagnostic, marker, detail = result.stderr.partition("Script evaluation error: ")
            if (prefix not in diagnostic or "Script language: PlutusV3" not in diagnostic.splitlines()
                    or "Protocol version: Version 10" not in diagnostic.splitlines() or not marker):
                raise ValueError(result.stderr.strip())
            detail = detail.split("Script base64", 1)[0].strip()
            reason = "budget" if "overspending" in detail.lower() else "evaluation"
            return {"result": "rejected", "reason": reason, "detail": detail}
        costs = json.loads(result.stdout)
        if (not isinstance(costs, list) or len(costs) != 1 or not isinstance(costs[0], dict)
                or costs[0].get("scriptHash") != self.script_hash):
            raise ValueError(f"expected costs for exactly the supplied {role} script")
        used = costs[0].get("executionUnits")
        if not isinstance(used, dict) or any(type(used.get(k)) is not int or not 0 < used[k] <= self.limits[k]
                                             for k in ("steps", "memory")):
            raise ValueError(f"invalid {role} execution units for the pinned ledger profile: {used}")
        return {"result": "accepted", "scriptHash": self.script_hash,
                "steps": used["steps"], "memory": used["memory"]}


def evaluate_purpose(envelope, purpose, transaction, work):
    """Evaluate a withdrawal, certificate, vote or proposal from an author suite."""
    if purpose not in ("withdraw", "certify", "vote", "propose"):
        raise ValueError(f"unsupported governance or staking purpose {purpose!r}")
    return PurposeEvaluator(envelope).evaluate(purpose, transaction, work)


def ledger_cases(envelope, target, work, issuer=ISSUER):
    evaluator = PurposeEvaluator(envelope)
    wrong_operations = {"rewarding": {"amount": 1}, "certifying": {"certificate": "register"},
                        "voting": {"voter": "committee"}, "proposing": {"proposal": "treasury"}}
    for purpose in PURPOSES if target == "multi" else (target,):
        valid = PURPOSES.index(purpose) if target == "multi" else 0
        cases = [("approved", True, valid, True, False), ("wrong action", False, valid + 1, True, False),
                 ("missing issuer", False, valid, False, False)]
        if target != "multi":
            cases.append(("wrong operation", False, valid, True, True))
        for name, expected, action, signer, wrong_detail in cases:
            tx = {"redeemer": {"int": action}, "signers": [issuer] if signer else []}
            if wrong_detail:
                tx.update(wrong_operations.get(purpose, {}))
            result = evaluator.evaluate(ROLES[purpose], tx, work)
            if result["result"] == "accepted":
                actual = {"result": "accepted", "executionUnits": {k: result[k] for k in ("memory", "steps")}}
            elif result["reason"] == "budget":
                raise ValueError(f"{purpose} {name} exceeded its ledger budget")
            else:
                actual = {"result": "rejected", "reason": "evaluation"}
            yield {"case": f"{purpose} {name}", "expected": "accepted" if expected else "rejected",
                   "transaction": {"purpose": purpose, "action": action, "requiredIssuer": signer,
                                   "wrongDetail": wrong_detail}, "actual": actual}


def main():
    with tempfile.TemporaryDirectory(prefix="spc-conway-purposes-") as directory:
        work = Path(directory)
        for target, entry in ENTRIES.items():
            envelope = work / (entry + ".plutus")
            checked(ROOT / "scripts/spc", "build", ROOT / "examples/purposes/purposes.gpr",
                    "--entry", entry, "--target", "plutus-v3-" + target, "--param-bytes", ISSUER, "-o", envelope)
            cases = list(ledger_cases(envelope, target, work))
            for case in cases:
                if case["expected"] != case["actual"]["result"]:
                    raise ValueError(f"{target}: {case}")
            print(f"{entry}: {len(cases)} offline Conway decisions matched.", flush=True)


if __name__ == "__main__":
    main()
