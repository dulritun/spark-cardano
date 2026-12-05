# SPDX-License-Identifier: Apache-2.0
# File: spend.py
# Abstract: Test accepted and rejected spends against a local Conway node.

"""Check a compiled spending validator against the launcher's disposable Conway node."""

import json
import os
from pathlib import Path
import subprocess
import sys
import time


def cli(*arguments, check=True):
    result = subprocess.run(
        ["cardano-cli", *arguments], capture_output=True, encoding="utf-8",
        env={**os.environ, "LC_ALL": "C.UTF-8"}, timeout=60,
    )
    if check and result.returncode:
        raise RuntimeError(f"cardano-cli {' '.join(map(str, arguments[:3]))} failed\n"
                           f"{result.stdout}{result.stderr}")
    return result


def query_utxos(*filters):
    return json.loads(cli("conway", "query", "utxo", *filters, "--output-json").stdout)


def wait_for_output(reference):
    deadline = time.monotonic() + 120
    while time.monotonic() < deadline:
        outputs = query_utxos("--tx-in", reference)
        if reference in outputs:
            return outputs[reference]
        time.sleep(1)
    raise RuntimeError(f"node did not confirm output {reference} within 120 seconds")


def sign(body, key):
    signed = body.with_suffix(".signed")
    cli("conway", "transaction", "sign", "--tx-body-file", body,
        "--signing-key-file", key, "--out-file", signed)
    return signed


def tx_id(signed):
    return cli("conway", "transaction", "txid", "--tx-file", signed, "--output-text").stdout.strip()


def run(work, validator, wallet, key, datum=7, matching_redeemer=None, rejected_redeemers=None):
    if matching_redeemer is None:
        if not isinstance(datum, int):
            raise ValueError("a record datum needs an explicit integer redeemer")
        matching_redeemer = datum
    if rejected_redeemers is None:
        rejected_redeemers = [matching_redeemer - 1]
    if isinstance(datum, int):
        datum = {"int": datum}
    datum_file = work / "datum.json"
    datum_file.write_text(json.dumps(datum), encoding="ascii")
    script_address = cli("address", "build", "--payment-script-file", validator).stdout.strip()
    locked_value = 10_000_000
    collateral_value = 5_000_000
    fee = 1_000_000
    wallet_outputs = query_utxos("--address", wallet)
    funding = next((ref for ref, out in sorted(wallet_outputs.items())
                    if set(out["value"]) == {"lovelace"}
                    and out["value"]["lovelace"] >= locked_value + collateral_value + fee), None)
    if funding is None:
        raise RuntimeError("test wallet needs a funded ADA-only input for the lock and collateral")

    lock_body = work / "lock.body"
    cli("conway", "transaction", "build", "--tx-in", funding,
        "--tx-out", f"{script_address}+{locked_value}", "--tx-out-inline-datum-file", datum_file,
        "--tx-out", f"{wallet}+{collateral_value}", "--change-address", wallet,
        "--out-file", lock_body)
    lock = sign(lock_body, key)
    cli("conway", "transaction", "submit", "--tx-file", lock)
    lock_id = tx_id(lock)
    locked, collateral = f"{lock_id}#0", f"{lock_id}#1"
    output = wait_for_output(locked)
    if (output["address"] != script_address or output["value"] != {"lovelace": locked_value}
            or output["inlineDatum"] != datum):
        raise RuntimeError(f"unexpected confirmed script output {locked}: {output}")
    reserve = query_utxos("--tx-in", collateral)[collateral]
    if reserve["address"] != wallet or reserve["value"] != {"lovelace": collateral_value}:
        raise RuntimeError(f"unexpected collateral output {collateral}: {reserve}")
    print(f"Confirmed lock with inline datum {datum} at {locked}", flush=True)

    protocol = work / "protocol.json"
    cli("conway", "query", "protocol-parameters", "--out-file", protocol)

    def signed_spend(label, redeemer):
        body = work / f"{label}.body"
        redeemer_file = work / f"{label}.json"
        data = {"int": redeemer} if isinstance(redeemer, int) else redeemer
        redeemer_file.write_text(json.dumps(data), encoding="ascii")
        # Raw construction lets failing predicates reach node submission. All
        # spends claim validity and use identical inputs, fee, outputs and budget.
        # The M4 release fixture uses about 28 million steps and 105,000
        # memory units under the pinned Conway profile.
        cli("conway", "transaction", "build-raw", "--script-valid", "--tx-in", locked,
            "--tx-in-script-file", validator, "--tx-in-inline-datum-present",
            "--tx-in-redeemer-file", redeemer_file, "--tx-in-execution-units", "(50000000,200000)",
            "--tx-in-collateral", collateral, "--tx-out", f"{wallet}+{locked_value - fee}",
            "--fee", str(fee), "--protocol-params-file", protocol, "--out-file", body)
        return sign(body, key)

    for index, redeemer in enumerate(rejected_redeemers):
        mismatch = signed_spend(f"rejected-{index}", redeemer)
        rejected = cli("conway", "transaction", "submit", "--tx-file", mismatch, check=False)
        diagnostic = rejected.stdout + rejected.stderr
        if (rejected.returncode == 0 or "ValidationTagMismatch" not in diagnostic
                or "FailedUnexpectedly" not in diagnostic or "overspending" in diagnostic.lower()):
            raise RuntimeError(f"expected the node to reject redeemer {redeemer} for script failure\n{diagnostic}")
        if query_utxos("--tx-in", locked, "--tx-in", collateral) != {locked: output, collateral: reserve}:
            raise RuntimeError("the rejected spend changed the script output or collateral")
        print(f"Node rejected redeemer {redeemer} for {locked} and preserved both inputs", flush=True)

    match = signed_spend("accepted", matching_redeemer)
    cli("conway", "transaction", "submit", "--tx-file", match)
    received = f"{tx_id(match)}#0"
    payout = wait_for_output(received)
    if payout["address"] != wallet or payout["value"] != {"lovelace": locked_value - fee}:
        raise RuntimeError(f"unexpected confirmed spend output {received}: {payout}")
    if query_utxos("--tx-in", locked, "--tx-in", collateral) != {collateral: reserve}:
        raise RuntimeError("confirmed spend must consume the script output and preserve collateral")
    print(f"Confirmed redeemer {matching_redeemer} consumed {locked} and paid {received}", flush=True)


if __name__ == "__main__":
    try:
        if not 5 <= len(sys.argv) <= 8:
            sys.exit("usage: spend.py DIRECTORY SCRIPT ADDRESS SIGNING_KEY "
                     "[DATUM_JSON [MATCHING_REDEEMER [REJECTED_REDEEMERS_JSON]]]")
        directory, script, address, signing_key = sys.argv[1:5]
        datum = json.loads(sys.argv[5]) if len(sys.argv) >= 6 else 7
        redeemer = int(sys.argv[6]) if len(sys.argv) >= 7 else None
        rejected = json.loads(sys.argv[7]) if len(sys.argv) == 8 else None
        run(Path(directory), Path(script), address, Path(signing_key), datum, redeemer, rejected)
    except (OSError, KeyError, ValueError, RuntimeError, subprocess.TimeoutExpired) as error:
        sys.exit(str(error))
