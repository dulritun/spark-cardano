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


def script_args(cli, work, purpose, envelope, script_hash, wrong_detail, tx_input):
    if purpose == "minting":
        asset = "1 " + script_hash + ".01"
        return ["--mint", asset, "--mint-script-file", envelope], "mint", "+" + asset
    if purpose == "spending":
        tx_input["address"] = checked(cli, "address", "build", "--payment-script-file", envelope,
                                      "--testnet-magic", "2")
        return ["--tx-in-script-file", envelope], "tx-in", ""
    if purpose == "rewarding":
        account = checked(cli, "conway", "stake-address", "build", "--stake-script-file", envelope,
                          "--testnet-magic", "2")
        return ["--withdrawal", account + ("+1" if wrong_detail else "+0"),
                "--withdrawal-script-file", envelope], "withdrawal", ""
    if purpose == "certifying":
        cert = work / "stake.cert"
        command = "registration-certificate" if wrong_detail else "deregistration-certificate"
        checked(cli, "conway", "stake-address", command, "--stake-script-file", envelope,
                "--key-reg-deposit-amt", "2000000", "--out-file", cert)
        return ["--certificate-file", cert, "--certificate-script-file", envelope], "certificate", ""
    if purpose == "voting":
        vote = work / "vote"
        role = "--cc-hot-script-hash" if wrong_detail else "--drep-script-hash"
        checked(cli, "conway", "governance", "vote", "create", "--yes", "--governance-action-tx-id",
                "03" * 32, "--governance-action-index", "0", role, script_hash, "--out-file", vote)
        return ["--vote-file", vote, "--vote-script-file", envelope], "vote", ""
    proposal = work / "proposal"
    common = ["--testnet", "--governance-action-deposit", "100000000000", "--anchor-url",
              "https://example.invalid/action", "--anchor-data-hash", "04" * 32,
              "--deposit-return-stake-key-hash", ISSUER, "--constitution-script-hash", script_hash,
              "--out-file", proposal]
    if wrong_detail:
        checked(cli, "conway", "governance", "action", "create-treasury-withdrawal",
                "--funds-receiving-stake-key-hash", ISSUER, "--transfer", "1", *common)
    else:
        checked(cli, "conway", "governance", "action", "create-protocol-parameters-update",
                "--min-fee-linear", "45", *common)
    return ["--proposal-file", proposal, "--proposal-script-file", envelope], "proposal", ""


def ledger_cases(envelope, target, work, issuer=ISSUER):
    cli = Path(shutil.which("cardano-cli") or "")
    if not cli.is_file() or not checked(cli, "--version").startswith("cardano-cli 11.7.0.0 - "):
        raise ValueError("install the pinned Cardano CLI with scripts/m2-setup-oracle")
    protocol = fixture(cli.parent, "spc-conway-protocol.json", PROFILE_SHA)
    history = fixture(cli.parent, "spc-conway-era-history.json", HISTORY_SHA)
    script_hash = checked(cli, "hash", "script", "--script-file", envelope)
    limits = json.loads(protocol.read_bytes())["maxTxExecutionUnits"]
    units = f"({limits['steps']},{limits['memory']})"
    for purpose in PURPOSES if target == "multi" else (target,):
        valid = PURPOSES.index(purpose) if target == "multi" else 0
        cases = [("approved", True, valid, True, False), ("wrong action", False, valid + 1, True, False),
                 ("missing issuer", False, valid, False, False)]
        if target != "multi":
            cases.append(("wrong operation", False, valid, True, True))
        for name, expected, action, signer, wrong_detail in cases:
            tx_input = {"address": KEY_ADDRESS, "value": {"lovelace": 200_000_000_000}}
            argv, witness, additional = script_args(cli, work, purpose, envelope, script_hash, wrong_detail, tx_input)
            body = work / "unsigned.tx"
            balance = 199_999_800_000
            if purpose == "proposing":
                balance -= 100_000_000_000
            elif purpose == "certifying":
                balance += -2_000_000 if wrong_detail else 2_000_000
            elif purpose == "rewarding" and wrong_detail:
                balance += 1
            required = ["--required-signer-hash", issuer] if signer else []
            checked(cli, "conway", "transaction", "build-raw", "--tx-in", TX_INPUT, *argv,
                    f"--{witness}-redeemer-value", str(action), f"--{witness}-execution-units", units, *required,
                    "--tx-out", f"{KEY_ADDRESS}+{balance}{additional}", "--fee", "200000",
                    "--protocol-params-file", protocol, "--out-file", body)
            utxo = save(work / "utxo.json", {TX_INPUT: tx_input})
            result = run(cli, "conway", "transaction", "calculate-plutus-script-cost", "offline",
                         "--start-time-posix", "1666656000", "--era-history-file", history,
                         "--protocol-params-file", protocol, "--utxo-file", utxo, "--tx-file", body)
            if result.returncode:
                if (not all(text in result.stderr for text in ("Plutus script at: ScriptWitnessIndex", script_hash,
                       "Script language: PlutusV3", "Protocol version: Version 10", "Script evaluation error:"))
                        or "overspending" in result.stderr.lower()):
                    raise ValueError(f"{purpose} {name}: {result.stderr}")
                actual = {"result": "rejected", "reason": "evaluation"}
            else:
                costs = json.loads(result.stdout)
                if len(costs) != 1 or costs[0]["scriptHash"] != script_hash:
                    raise ValueError(f"unexpected ledger result for {purpose} {name}: {result.stdout}")
                actual = {"result": "accepted", "executionUnits": costs[0]["executionUnits"]}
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
