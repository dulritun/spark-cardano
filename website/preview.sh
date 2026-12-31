#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# File: preview.sh
# Abstract: Stage only the public website assets and preview both URL layouts
# on the local loopback interface.

set -eu
cd "$(dirname "$0")/.."
stage=$(mktemp -d "${TMPDIR:-/tmp}/spc-site.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
python3 website/stage.py "$stage/site"
python3 website/stage.py "$stage/site/spark-cardano"
port=${1:-8765}
printf 'Local preview at http://127.0.0.1:%s/ and http://127.0.0.1:%s/spark-cardano/\n' "$port" "$port"
python3 -m http.server "$port" --bind 127.0.0.1 --directory "$stage/site"
