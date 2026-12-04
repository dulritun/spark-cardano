# SPDX-License-Identifier: Apache-2.0
# File: cleanup.py
# Abstract: Test how the local testnet launcher shuts down its node process.

"""Exercise shutdown of the local testnet launcher's directly owned node."""

from contextlib import contextmanager
from pathlib import Path
import runpy
import signal
import subprocess
import sys
import unittest

LAUNCHER = Path(__file__).resolve().parents[3] / "scripts" / "m2-testnet-check"
stop_node = runpy.run_path(str(LAUNCHER))["stop_node"]


@contextmanager
def child(source):
    with subprocess.Popen([sys.executable, "-c", source], stdin=subprocess.PIPE,
                          start_new_session=True) as process:
        try:
            yield process
        finally:
            if process.poll() is None:
                process.kill()


class NodeShutdown(unittest.TestCase):
    def test_exits_on_eof(self):
        with child("import sys; sys.stdin.buffer.read()") as node:
            stop_node(node, timeout=5)
            self.assertEqual(node.returncode, 0)

    def test_kills_only_the_unresponsive_child(self):
        with child("import sys; sys.exit(sys.stdin.buffer.read() != b'ping')") as other:
            with child("import time; time.sleep(60)") as node:
                stop_node(node, timeout=0.2)
                self.assertEqual(node.returncode, -signal.SIGKILL)
            other.communicate(b"ping", timeout=5)
            self.assertEqual(other.returncode, 0)

    def test_already_exited(self):
        with child("raise SystemExit(3)") as node:
            node.wait(timeout=5)
            stop_node(node, timeout=1)
            self.assertEqual(node.returncode, 3)


if __name__ == "__main__":
    unittest.main()
