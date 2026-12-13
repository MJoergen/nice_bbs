#!/usr/bin/env python3
"""Run src/bbs.bas in niceemu, and call it through tools/bridge.py.

Usage: tests/test_bbs.py CARD

Each test has a copy of CARD, the image that "make card" makes, and a run
of the BBS of its own. Only the Python standard library is used.
"""

import os
import shutil
import socket
import sys
import tempfile
import time
import unittest
from typing import List

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))
from bridge import KEYS, Bbs  # noqa: E402
from format import listed  # noqa: E402
from lib.tcppeer import Conn, Script, Segment  # noqa: E402

CARD = ""
SOURCE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "src", "bbs.bas")
BANNER = b"\r\nNICE BBS V0.1\r\nA bulletin board in BASIC on a MEGA65\r\n\r\n"
# As KEYS, with lines that change the settings between the LOAD and the RUN
LOAD = 'IP "10.0.0.9"\rLOAD "BBS/BBS"\r'


def get(s: socket.socket, n: int) -> bytes:
    """n bytes, or fewer when the BBS closes."""
    data = b""
    while len(data) < n:
        part = s.recv(n - len(data))
        if not part:
            break
        data += part
    return data


class Vanish(Script):
    """A peer that sends its FIN after the banner, and then is gone."""

    gone = False

    def on_data(self, c: Conn, data: bytes) -> None:
        if c.received == BANNER:
            c.close()
            self.gone = True

    def on_segment(self, c: Conn, s: Segment) -> bool:
        return not self.gone


class TestBbs(unittest.TestCase):
    def start(self, keys: str = KEYS, ready: str = "^Port 2323, ") -> Bbs:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        card = shutil.copy(CARD, tmp.name)
        bbs = Bbs(card, keys=keys)
        self.addCleanup(bbs.close)
        self.assertTrue(bbs.wait(ready), bbs.console)
        return bbs

    def call(self, bbs: Bbs) -> socket.socket:
        """A caller who got the banner; the channel may take a moment to listen."""
        end = time.monotonic() + 10
        while True:
            s = socket.create_connection(("127.0.0.1", bbs.port), timeout=10)
            self.addCleanup(s.close)
            try:
                banner = get(s, len(BANNER))
            except ConnectionResetError:
                banner = b""
            if banner or time.monotonic() > end:
                self.assertEqual(banner, BANNER, bbs.console)
                return s
            s.close()
            time.sleep(0.05)

    def test_source_is_as_listed(self) -> None:
        with open(SOURCE, encoding="ascii") as f:
            self.assertEqual(f.read(), listed(CARD, SOURCE), "make format writes it so")

    def test_greets_and_echoes(self) -> None:
        bbs = self.start()
        s = self.call(bbs)
        for data in (b"hello\r\n", bytes(range(256)), b"x" * 5000):
            s.sendall(data)
            self.assertEqual(get(s, len(data)), data)
        self.assertTrue(bbs.wait(r"^\d\d:\d\d:\d\d  1  10\.0\.0\.2         connected$"), bbs.console)

    def test_callers_one_after_another(self) -> None:
        bbs = self.start()
        for k in range(1, 6):
            s = self.call(bbs)
            s.sendall(b"call %d" % k)
            self.assertEqual(get(s, 6), b"call %d" % k)
            s.close()
            self.assertTrue(bbs.wait("hung up$", count=k), bbs.console)

    def test_half_close(self) -> None:
        """What came before the caller's FIN is answered, and then the BBS closes."""
        bbs = self.start()
        s = self.call(bbs)
        s.sendall(b"y" * 1000)
        s.shutdown(socket.SHUT_WR)
        self.assertEqual(get(s, 2000), b"y" * 1000)

    def test_reset(self) -> None:
        """A caller whose connection is reset does not stop the server."""
        bbs = self.start()
        conn = bbs.connect(Script())
        self.assertTrue(bbs.wait("connected$"), bbs.console)
        with bbs.peer.lock:
            conn.rst()
        self.assertTrue(bbs.wait("lost, error 54$"), bbs.console)
        self.call(bbs)

    def test_vanished(self) -> None:
        """A peer that vanished in the close is reset after TCLOSE."""
        bbs = self.start(LOAD + "130 TCLOSE = 1E6\rRUN\r")
        bbs.connect(Vanish())
        self.assertTrue(bbs.wait("gone, reset$"), bbs.console)
        self.call(bbs)

    def test_second_caller(self) -> None:
        """One caller at a time: another gets no banner, and does no harm."""
        bbs = self.start()
        s = self.call(bbs)
        with socket.create_connection(("127.0.0.1", bbs.port), timeout=1) as other:
            try:
                data = other.recv(1)
            except (ConnectionResetError, socket.timeout):
                data = b""
            self.assertEqual(data, b"")
        s.sendall(b"still here")
        self.assertEqual(get(s, 10), b"still here")

    def test_q_stops(self) -> None:
        self.start(KEYS + "q", ready=r"^The server is stopped\nREADY\.$")


def main(argv: List[str]) -> None:
    global CARD
    if len(argv) < 2:
        sys.exit(__doc__)
    CARD = argv.pop(1)
    unittest.main(argv=argv)


if __name__ == "__main__":
    main(sys.argv)
