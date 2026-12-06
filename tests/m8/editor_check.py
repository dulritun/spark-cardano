#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# File: editor_check.py
# Abstract: Exercise project navigation and formatting through the official
#   Ada Language Server using the same workspace an editor would open.

import json
import os
from pathlib import Path
from queue import Queue
import subprocess
import sys
import tempfile
from threading import Thread

EXAMPLES = Path(__file__).resolve().parents[2] / "examples"


def receive(stream, messages):
    while line := stream.readline():
        headers = {}
        while line.strip():
            key, value = line.decode("ascii").split(":", 1)
            headers[key.lower()] = value
            line = stream.readline()
        messages.put(json.loads(stream.read(int(headers["content-length"]))))


def check(server, directory):
    process = subprocess.Popen([server], cwd=EXAMPLES, env={**os.environ, "ALS_HOME": directory},
                               stdin=subprocess.PIPE, stdout=subprocess.PIPE)
    messages = Queue()
    Thread(target=receive, args=(process.stdout, messages), daemon=True).start()

    def send(message):
        data = json.dumps({"jsonrpc": "2.0", **message}).encode()
        process.stdin.write(f"Content-Length: {len(data)}\r\n\r\n".encode() + data)
        process.stdin.flush()

    def request(identifier, method, params):
        send({"id": identifier, "method": method, "params": params})
        while True:
            response = messages.get(timeout=60)
            if "method" in response and "id" in response:
                send({"id": response["id"], "result": None})
            elif response.get("id") == identifier:
                if "error" in response:
                    raise RuntimeError(f'{method}: {response["error"]}')
                return response["result"]

    try:
        request(1, "initialize", {"processId": None, "rootUri": EXAMPLES.as_uri(), "capabilities": {},
                                 "workspaceFolders": [{"uri": EXAMPLES.as_uri(), "name": "examples"}]})
        send({"method": "initialized", "params": {}})
        source = EXAMPLES / "minting/issued_token.adb"
        document = {"uri": source.as_uri()}
        # Change only the editor buffer so a formatter must propose an edit.
        text = source.read_text().replace("   return Cardano.Contexts.Signed_By", "return   Cardano.Contexts.Signed_By")
        send({"method": "textDocument/didOpen", "params": {
            "textDocument": {**document, "languageId": "ada", "version": 1, "text": text}}})
        line, source_line = next((i, line) for i, line in enumerate(text.splitlines()) if "Contexts.Signed_By" in line)
        locations = request(2, "textDocument/definition", {
            "textDocument": document, "position": {"line": line, "character": source_line.index("Signed_By") + 2}})
        if isinstance(locations, dict):
            locations = [locations]
        expected = (EXAMPLES.parent / "library/cardano-contexts.ads").as_uri()
        assert locations and any(l.get("uri", l.get("targetUri")) == expected for l in locations)
        edits = request(3, "textDocument/formatting", {
            "textDocument": document, "options": {"tabSize": 3, "insertSpaces": True}})
        assert edits and all("newText" in edit and "range" in edit for edit in edits)
        request(4, "shutdown", None)
        send({"method": "exit", "params": None})
        if process.wait(timeout=10):
            raise RuntimeError("language server failed to shut down cleanly")
    finally:
        if process.poll() is None:
            process.kill()
            process.wait()


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="spc-editor-") as work:
        check(sys.argv[1], work)
    print("Ada project navigation and formatting passed.")
