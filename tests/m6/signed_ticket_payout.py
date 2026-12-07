# SPDX-License-Identifier: Apache-2.0
# File: signed_ticket_payout.py
# Abstract: Exercise a typed ticket payout with genuine native assets on the
#   disposable Conway network and verify the complete output inventory.

import hashlib
import json
import os
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tests/m2/testnet"))
from escrow import identity
from spend import cli, query_utxos, sign, tx_id, wait_for_output


def native_policy(directory, label, signer, expiry):
    path = directory / (label + ".script")
    path.write_text(json.dumps({"type": "all", "scripts": [
        {"type": "sig", "keyHash": signer}, {"type": "before", "slot": expiry}]}))
    return path, cli("hash", "script", "--script-file", path).stdout.strip()


def value(ada, assets):
    result = {"lovelace": ada}
    for (policy, name), quantity in assets.items():
        if quantity:
            result.setdefault(policy, {})[name] = quantity
    return result


def asset_terms(assets):
    return "+".join(f"{quantity} {policy}.{name}" for (policy, name), quantity in assets.items() if quantity)


def check(work, script, wallet, key):
    if os.environ.get("CARDANO_NODE_NETWORK_ID") != "42":
        raise ValueError("the fixture requires disposable network magic 42")
    work.mkdir()
    payee = identity(work, "recipient")
    vkey = work / "issuer.vkey"
    cli("key", "verification-key", "--signing-key-file", key, "--verification-key-file", vkey)
    signer = cli("address", "key-hash", "--payment-verification-key-file", vkey).stdout.strip()
    contract = cli("address", "build", "--payment-script-file", script).stdout.strip()
    slot = json.loads(cli("conway", "query", "tip").stdout)["slot"]
    expiry = slot + 300
    mint, policy = native_policy(work, "ticket", signer, expiry)
    other_mint, other = native_policy(work, "other", signer, expiry + 1)
    name = b"TICKET".hex()
    ticket, lookalike, wrong_name = (policy, name), (other, name), (policy, b"RETURN".hex())
    inventory = {ticket: 2, lookalike: 1, wrong_name: 1}
    datum = {"constructor": 0, "fields": [{"bytes": payee["hash"]}, {"bytes": policy}, {"bytes": name}]}
    datum_path = work / "datum.json"
    datum_path.write_text(json.dumps(datum))
    funding = next(ref for ref, row in query_utxos("--address", wallet).items()
                   if set(row["value"]) == {"lovelace"} and row["value"]["lovelace"] > 25_000_000)
    setup = work / "lock.body"
    minted = asset_terms(inventory)
    cli("conway", "transaction", "build", "--tx-in", funding,
        "--mint", minted, "--mint-script-file", mint, "--mint-script-file", other_mint,
        "--invalid-hereafter", str(expiry), "--tx-out", f"{contract}+15000000+{minted}",
        "--tx-out-inline-datum-file", datum_path, "--tx-out", f"{wallet}+6000000",
        "--change-address", wallet, "--out-file", setup)
    locked_tx = sign(setup, key)
    cli("conway", "transaction", "submit", "--tx-file", locked_tx)
    setup_id = tx_id(locked_tx)
    locked, collateral = setup_id + "#0", setup_id + "#1"
    wait_for_output(collateral)
    filters = ("--tx-in", locked, "--tx-in", collateral)
    original = query_utxos(*filters)
    assert original[locked]["address"] == contract and original[locked]["inlineDatum"] == datum
    assert original[locked]["value"] == value(15_000_000, inventory)
    assert original[collateral]["address"] == wallet and original[collateral]["value"] == {"lovelace": 6_000_000}
    protocol = work / "protocol.json"
    cli("conway", "query", "protocol-parameters", "--out-file", protocol)

    def spend(label, selected, recipient, amount):
        remainder = {asset: qty - selected.get(asset, 0) for asset, qty in inventory.items()}
        payout = f"{recipient}+{amount}"
        if selected:
            payout += "+" + asset_terms(selected)
        body = work / (label + ".body")
        cli("conway", "transaction", "build-raw", "--script-valid", "--tx-in", locked,
            "--tx-in-script-file", script, "--tx-in-inline-datum-present",
            "--tx-in-redeemer-value", "1", "--tx-in-execution-units", "(1000000000,1500000)",
            "--tx-in-collateral", collateral, "--tx-out", f"{payee['address']}+{14_000_000-amount}+{asset_terms(remainder)}",
            "--tx-out", payout, "--fee", "1000000", "--protocol-params-file", protocol, "--out-file", body)
        return sign(body, key)

    negatives = [
        ("sibling-only", {}, payee["address"], 5_000_000),
        ("wrong-policy", {lookalike: 1}, payee["address"], 5_000_000),
        ("wrong-name", {wrong_name: 1}, payee["address"], 5_000_000),
        ("quantity-two", {ticket: 2}, payee["address"], 5_000_000),
        ("wrong-recipient", {ticket: 1}, wallet, 5_000_000),
        ("underpay", {ticket: 1}, payee["address"], 4_999_999),
    ]
    for label, selected, recipient, ada in negatives:
        trial = spend(label, selected, recipient, ada)
        result = cli("conway", "transaction", "submit", "--tx-file", trial, check=False)
        diagnostic = result.stdout + result.stderr
        if (not result.returncode or "ValidationTagMismatch" not in diagnostic
                or "FailedUnexpectedly" not in diagnostic or "overspending" in diagnostic.lower()):
            raise RuntimeError(f"{label}: expected a script rejection, got {diagnostic}")
        assert query_utxos(*filters) == original
    accepted = spend("accepted", {ticket: 1}, payee["address"], 5_000_000)
    cli("conway", "transaction", "submit", "--tx-file", accepted)
    txid = tx_id(accepted)
    expected = [value(9_000_000, {ticket: 1, lookalike: 1, wrong_name: 1}), value(5_000_000, {ticket: 1})]
    for index, balance in enumerate(expected):
        out = wait_for_output(f"{txid}#{index}")
        assert out["address"] == payee["address"] and out["value"] == balance
    assert query_utxos(*filters) == {collateral: original[collateral]}
    raw = bytes.fromhex(json.loads(script.read_bytes())["cborHex"])
    report = dict(scriptHash=cli("hash", "script", "--script-file", script).stdout.strip(),
                  scriptBytesSha256=hashlib.sha256(raw).hexdigest(), setup=setup_id, txid=txid, spent=locked,
                  acceptedIndex=1, acceptedLovelace=5_000_000, acceptedQuantity=1,
                  policyId=policy, tokenName=name, otherPolicyId=other, payee=payee["hash"],
                  rejected=[row[0] for row in negatives], collateralIntact=True)
    print("Ticket payout verification " + json.dumps(report), flush=True)


if __name__ == "__main__":
    check(Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3], Path(sys.argv[4]))
