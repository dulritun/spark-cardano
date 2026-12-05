# SPDX-License-Identifier: Apache-2.0
# File: signed_purposes.py
# Abstract: Exercise one serialized validator at six purposes on an isolated
#   Conway network with a test constitution, stake credential and DRep.

import argparse
from hashlib import blake2b
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
from pathlib import Path
import subprocess
import sys
from threading import Thread

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tests/m2/testnet"))
from spend import cli, query_utxos, sign, tx_id, wait_for_output


def configure(network, work, existing):
    work.mkdir()
    vkey = work / "issuer.vkey"
    if existing:
        cli("key", "verification-key", "--signing-key-file", existing, "--verification-key-file", vkey)
    else:
        cli("address", "key-gen", "--verification-key-file", vkey, "--signing-key-file", work / "issuer.skey")
    issuer = cli("address", "key-hash", "--payment-verification-key-file", vkey).stdout.strip()
    envelope = work / "multi.plutus"
    subprocess.run([ROOT / "scripts/spc", "build", ROOT / "examples/purposes/purposes.gpr", "--entry",
                    "Approve_Multiple", "--target", "plutus-v3-multi", "--param-bytes", issuer,
                    "-o", envelope], check=True)
    policy = cli("hash", "script", "--script-file", envelope).stdout.strip()
    config = network / "configuration.yaml"
    cfg = json.loads(config.read_bytes())
    protocol = cfg["Configuration"]["Protocol"]
    genesis = network / protocol["ConwayGenesisFile"]
    original = genesis.read_bytes()
    if blake2b(original, digest_size=32).hexdigest() != protocol["ConwayGenesisHash"]:
        raise ValueError("generated Conway genesis and configuration hash disagree")
    data = json.loads(original)
    data["constitution"]["script"] = policy
    # Keep the test proposal live across short disposable epochs.
    data["govActionLifetime"] = 8
    genesis.write_text(json.dumps(data, indent=2) + "\n")
    protocol["ConwayGenesisHash"] = blake2b(genesis.read_bytes(), digest_size=32).hexdigest()
    config.write_text(json.dumps(cfg, indent=2) + "\n")


def run(work, address, funding_key, existing):
    issuer_key = existing or work / "issuer.skey"
    issuer = cli("address", "key-hash", "--payment-verification-key-file", work / "issuer.vkey").stdout.strip()
    script = work / "multi.plutus"
    policy = cli("hash", "script", "--script-file", script).stdout.strip()
    params = json.loads(cli("conway", "query", "protocol-parameters", "--output-json").stdout)
    stake_deposit = str(params["stakeAddressDeposit"])
    drep_deposit = str(params["dRepDeposit"])
    proposer_deposit = str(params["govActionDeposit"])
    reward = cli("conway", "stake-address", "build", "--stake-script-file", script).stdout.strip()
    contract = cli("address", "build", "--payment-script-file", script).stdout.strip()
    source = max(query_utxos("--address", address).items(), key=lambda x: x[1]["value"]["lovelace"])[0]
    setup = work / "setup.body"
    cli("conway", "transaction", "build", "--tx-in", source, "--tx-out", f"{address}+6000000",
        "--tx-out", f"{contract}+5000000", "--tx-out-inline-datum-value", "0",
        "--change-address", address, "--out-file", setup)
    signed = sign(setup, funding_key)
    cli("conway", "transaction", "submit", "--tx-file", signed)
    setup_id = tx_id(signed)
    coll, locked, source = (setup_id + "#" + str(i) for i in range(3))
    original_collateral = wait_for_output(coll)
    wait_for_output(locked)
    # Locate ordinary change by its content rather than assuming CLI output ordering.
    def available():
        funds = {ref: u for ref, u in query_utxos("--address", address).items()
                 if ref != coll and u["value"]["lovelace"] > 10_000_000}
        return max(funds, key=lambda ref: funds[ref]["value"]["lovelace"])
    source = available()
    records = []

    def submit(label, arguments, witness, action):
        nonlocal source
        prior = query_utxos("--tx-in", source, "--tx-in", coll)
        body = work / (label + ".body")
        def build(rd):
            return cli("conway", "transaction", "build", "--tx-in", source, "--tx-in-collateral", coll,
                       *arguments, "--" + witness + "-script-file", script,
                       *(["--tx-in-inline-datum-present"] if witness == "tx-in" else []),
                       "--" + witness + "-redeemer-value", str(rd), "--required-signer-hash", issuer,
                       "--change-address", address, "--out-file", body, check=False)
        wrong = build(action + 1)
        if not wrong.returncode or "execution" not in (wrong.stderr + wrong.stdout).lower():
            raise RuntimeError(f"{label} did not reject the incorrect redeemer: {wrong.stderr}")
        accepted = build(action)
        if accepted.returncode:
            raise RuntimeError(f"{label} build failed: {accepted.stderr}")
        tx = sign(body, funding_key)
        absent = cli("conway", "transaction", "submit", "--tx-file", tx, check=False)
        if not absent.returncode or "MissingVKeyWitnesses" not in absent.stderr:
            raise RuntimeError(f"{label} did not reject the missing issuer witness: {absent.stderr}")
        if query_utxos("--tx-in", source, "--tx-in", coll) != prior:
            raise RuntimeError(f"{label} negative controls changed input or collateral")
        cli("conway", "transaction", "sign", "--tx-body-file", body, "--signing-key-file", funding_key,
            "--signing-key-file", issuer_key, "--out-file", tx)
        cli("conway", "transaction", "submit", "--tx-file", tx)
        tid = tx_id(tx)
        wait_for_output(tid + "#0")
        if query_utxos("--tx-in", source) or query_utxos("--tx-in", coll) != {coll: original_collateral}:
            raise RuntimeError(f"{label} settlement or collateral mismatch")
        source = available()
        records.append({"operation": label, "purposeTag": action, "txid": tid})
        print("Confirmed multi-purpose " + label + " " + tid, flush=True)
        return tid

    mint = ["--mint", f"1 {policy}.01"]
    # The positive mint and its burn leave no residual token.
    submit("mint", mint, "mint", 0)
    submit("burn", ["--mint", f"-1 {policy}.01"], "mint", 0)
    # A spending witness has to stay next to its input in Cardano CLI option order.
    submit("spend", ["--tx-in", locked], "tx-in", 1)

    def cert(label, cmd, deposit):
        dest = work / (label + ".cert")
        cli("conway", *cmd, "--key-reg-deposit-amt", deposit, "--out-file", dest)
        return dest
    stake = ["--stake-script-file", script]
    reg = cert("stake", ["stake-address", "registration-certificate", *stake], stake_deposit)
    register_drep = cert("drep", ["governance", "drep", "registration-certificate",
                                  "--drep-script-hash", policy], drep_deposit)
    submit("register-stake", ["--certificate-file", reg], "certificate", 3)
    submit("withdraw", ["--withdrawal", reward + "+0"], "withdrawal", 2)
    submit("register-drep", ["--certificate-file", register_drep], "certificate", 3)
    # Online Cardano CLI verifies the anchor. Serve only this public fixture
    # from loopback, independent of external hosting or DNS.
    content = b'{"title":"Disposable local network test"}'
    class Anchor(BaseHTTPRequestHandler):
        def do_GET(self):
            self.send_response(200)
            self.send_header("Content-Length", str(len(content)))
            self.end_headers()
            self.wfile.write(content)

        def log_message(self, *args):
            pass

    with HTTPServer(("127.0.0.1", 0), Anchor) as server:
        worker = Thread(target=server.serve_forever, daemon=True)
        worker.start()
        try:
            proposal = work / "action.json"
            cli("conway", "governance", "action", "create-protocol-parameters-update", "--testnet",
                "--governance-action-deposit", proposer_deposit, "--deposit-return-stake-address", reward,
                "--constitution-script-hash", policy, "--anchor-url", f"http://127.0.0.1:{server.server_port}/action",
                "--anchor-data-hash", blake2b(content, digest_size=32).hexdigest(), "--min-fee-linear", "45",
                "--out-file", proposal)
            proposed = submit("propose", ["--proposal-file", proposal], "proposal", 5)
        finally:
            server.shutdown()
            worker.join()
    vote = work / "vote.json"
    cli("conway", "governance", "vote", "create", "--abstain", "--governance-action-tx-id", proposed,
        "--governance-action-index", "0", "--drep-script-hash", policy, "--out-file", vote)
    submit("vote", ["--vote-file", vote], "vote", 4)
    if {r["purposeTag"] for r in records} != set(range(6)):
        raise RuntimeError("missing approved purpose")
    print("Purpose verification " + json.dumps({"scriptHash": policy, "issuer": issuer, "checks": records}),
          flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_subparsers(dest="mode", required=True)
    setup = modes.add_parser("configure")
    setup.add_argument("network", type=Path)
    execute = modes.add_parser("run")
    for p in (setup, execute):
        p.add_argument("work", type=Path)
        p.add_argument("--issuer-key", type=Path)
    execute.add_argument("address")
    execute.add_argument("funding_key", type=Path)
    opts = parser.parse_args()
    if opts.mode == "configure":
        configure(opts.network, opts.work, opts.issuer_key)
    else:
        run(opts.work, opts.address, opts.funding_key, opts.issuer_key)
