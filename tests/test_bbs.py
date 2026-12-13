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

    def check(self, s: socket.socket, data: bytes, answer: bytes) -> None:
        """The BBS understands data as the lines of answer, and no more: a
        line after it, which is answered last, shows that."""
        answer += b"end\r\n"
        s.sendall(data + b"end\r\n")
        self.assertEqual(get(s, len(answer)), answer, data)

    def test_greets_and_answers(self) -> None:
        bbs = self.start()
        s = self.call(bbs)
        self.check(s, b"hello\r\n", b"hello\r\n")
        self.check(s, b"line\r\n" * 500, b"line\r\n" * 500)
        self.assertTrue(bbs.wait(r"^\d\d:\d\d:\d\d  1  10\.0\.0\.2         connected$"), bbs.console)

    def test_line_ends(self) -> None:
        s = self.call(self.start())
        self.check(s, b"a\r\nb\rc\nd\r\0e\r\n", b"a\r\nb\r\nc\r\nd\r\ne\r\n")
        self.check(s, b"\r\n\r\r\n\n\r\0\n", b"\r\n" * 6)

    def test_line_editor(self) -> None:
        s = self.call(self.start())
        for data, answer in ((b"abx\x08c\x7fd", b"abd"),
                             (b"\x08\x7fa\x08\x08b", b"b"),
                             ("sø\x08ål\x7f".encode(), "så".encode()),
                             (bytes(range(1, 8)) + b"\t\x0b\x1b[2J\x1f ~", b"[2J ~"),
                             (b"x" * 1000, b"x" * 78),
                             (b"x" * 77 + b"yz\x08w", b"x" * 77 + b"w"),
                             ("ø".encode() * 1000, "ø".encode() * 78)):
            self.check(s, data + b"\r\n", answer + b"\r\n")

    def test_telnet(self) -> None:
        """Options and subnegotiations are dropped, also inside of a letter,
        and only DO TIMING-MARK, of telnet's Ctrl-C, has an answer."""
        s = self.call(self.start())
        for data, answer in ((b"\xff\xfb\x18a\xff\xfc\x01b\xff\xfd\x0dc\xff\xfe\x0ad", b"abcd"),
                             (b"a\xff\xfa\x18\0x\r\n\xff\xffy\xf0\xff\xf0b", b"ab"),
                             (b"a\xff\xf1b\xff\xffc", b"abc"),
                             (b"\xc3\xff\xfb\x01\xb8", b"\xc3\xb8")):
            self.check(s, data + b"\r\n", answer + b"\r\n")
        self.check(s, b"a\xff\xf4\xff\xfd\x06b\r\n", b"\xff\xfc\x06ab\r\n")
        self.check(s, b"a\r\xff\xfb\x01\nb\n", b"a\r\nb\r\n")

    def test_utf8(self) -> None:
        s = self.call(self.start())
        latin1 = bytes(range(0xA0, 0x100)).decode("latin-1")
        for data, answer in (("æøåÆØÅ".encode(), "æøåÆØÅ".encode()),
                             (latin1[:48].encode(), latin1[:48].encode()),
                             (latin1[48:].encode(), latin1[48:].encode()),
                             ("5 €, 😀, łšœ.".encode(), b"5 ?, ?, ???."),
                             (b"a\xc2\x9b2Jb", b"a2Jb"),
                             (b"a\x9b\xb8\xc0\xaf\xf5\xfeb", b"ab"),
                             (b"\xc3a\xe2\x82b\xf0\x9f\xc3\xb8", b"ab\xc3\xb8"),
                             (b"\xc3", b"")):
            self.check(s, data + b"\r\n", answer + b"\r\n")

    def test_split(self) -> None:
        """A segment for each byte, with time between them for the BBS to
        read it: an option, a subnegotiation, letters, and CR LF."""
        bbs = self.start()
        conn = bbs.connect(Script())
        self.assertTrue(bbs.wait("connected$"), bbs.console)
        for byte in b"\xff\xfb\x18a\xff\xfa\x18\0\xff\xf0\xc3\xb8\xe2\x82\xac\r\nb\r\n":
            with bbs.peer.lock:
                conn.send(bytes([byte]))
            time.sleep(0.03)
        answer = BANNER + "aø?\r\nb\r\n".encode()
        end = time.monotonic() + 10
        while len(conn.received) < len(answer) and time.monotonic() < end:
            time.sleep(0.02)
        self.assertEqual(conn.received, answer)

    def test_long_output(self) -> None:
        """A text whose UTF-8 does not fit in a string of BASIC."""
        bbs = self.start(LOAD + "100 VER$ = STRING$(200, CHR$(248))\rRUN\r")
        s = socket.create_connection(("127.0.0.1", bbs.port), timeout=10)
        self.addCleanup(s.close)
        banner = BANNER.replace(b"V0.1", "ø".encode() * 200)
        self.assertEqual(get(s, len(banner)), banner)

    def test_next_caller_starts_afresh(self) -> None:
        """Half a line, letter, or option of a caller is not the next one's."""
        bbs = self.start()
        for k, data in enumerate((b"half", b"\xc3", b"\xff\xfa", b"a\r"), 1):
            s = self.call(bbs)
            self.check(s, b"", b"")
            s.sendall(data)
            s.close()
            self.assertTrue(bbs.wait("hung up$", count=2 * k - 1), bbs.console)
            s = self.call(bbs)
            self.check(s, b"\n\xb8x\r\n", b"\r\nx\r\n")
            s.close()
            self.assertTrue(bbs.wait("hung up$", count=2 * k), bbs.console)

    def test_callers_one_after_another(self) -> None:
        bbs = self.start()
        for k in range(1, 6):
            s = self.call(bbs)
            self.check(s, b"call %d\r\n" % k, b"call %d\r\n" % k)
            s.close()
            self.assertTrue(bbs.wait("hung up$", count=k), bbs.console)

    def test_half_close(self) -> None:
        """What came before the caller's FIN is answered, and then the BBS closes."""
        bbs = self.start()
        s = self.call(bbs)
        s.sendall(b"yes\r\n" * 200 + b"no line")
        s.shutdown(socket.SHUT_WR)
        self.assertEqual(get(s, 2000), b"yes\r\n" * 200)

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
        self.check(s, b"still here\r\n", b"still here\r\n")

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
