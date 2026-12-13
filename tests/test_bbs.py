#!/usr/bin/env python3
"""Run src/bbs.bas in niceemu, and call it through tools/bridge.py.

Usage: tests/test_bbs.py CARD

Each test has a copy of CARD, the image that "make card" makes, and a run
of the BBS of its own. Only the Python standard library is used.
"""

import os
import re
import shutil
import socket
import struct
import subprocess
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
# It starts with DO BINARY, for the letters that GNU telnet would drop
BANNER = b"\xff\xfd\0\r\nNICE BBS V0.1\r\nA bulletin board in BASIC on a MEGA65\r\n\r\n"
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
        bbs = self.boot(keys)
        self.assertTrue(bbs.wait(ready), bbs.console)
        return bbs

    def boot(self, keys: str) -> Bbs:
        """test_board.py has the board's."""
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        bbs = Bbs(shutil.copy(CARD, tmp.name), keys=keys)
        self.addCleanup(bbs.close)
        return bbs

    def call(self, bbs: Bbs) -> socket.socket:
        """A caller who got the banner; the channel may take a moment to listen."""
        end = time.monotonic() + 10
        while True:
            s = socket.create_connection((bbs.host, bbs.port), timeout=10)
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
        self.assertTrue(bbs.wait(r"^\d\d:\d\d:\d\d  1  " + re.escape(f"{bbs.caller:15}") + "  connected$"), bbs.console)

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
        s = self.call(bbs)
        s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        for byte in b"\xff\xfb\x18a\xff\xfa\x18\0\xff\xf0\xc3\xb8\xe2\x82\xac\r\nb\r\n":
            s.sendall(bytes([byte]))
            time.sleep(0.05)
        answer = "aø?\r\nb\r\n".encode()
        self.assertEqual(get(s, len(answer)), answer)

    def test_long_output(self) -> None:
        """A text whose UTF-8 does not fit in a string of BASIC."""
        bbs = self.start(LOAD + "100 VER$ = STRING$(200, CHR$(248))\rRUN\r")
        s = socket.create_connection((bbs.host, bbs.port), timeout=10)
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
        s = self.call(bbs)
        s.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
        s.close()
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
        try:                            # the board does not answer, and the bridge does
            with socket.create_connection((bbs.host, bbs.port), timeout=1) as other:
                data = other.recv(1)
        except (ConnectionResetError, socket.timeout):
            data = b""
        self.assertEqual(data, b"")
        self.check(s, b"still here\r\n", b"still here\r\n")

    def test_ctrl_c_stops(self) -> None:
        """Whether BASIC takes it as its break, or the GET of the main loop."""
        self.start(KEYS + "\x03", ready=r"^(The server is stopped|Break in \d+\n.*)\nREADY\.$")

    def test_q_stops(self) -> None:
        self.start(KEYS + "q", ready=r"^The server is stopped\nREADY\.$")


class TestStore(unittest.TestCase):
    """The store alone: lines from 20000 on, in place of the main loop, call it."""

    TIME = r"\d{4}-\d\d-\d\d \d\d:\d\d:\d\d"
    POST = ('BN(1) = 2: BD$(1, 1) = "The first line.": BD$(1, 2) = "@1|9|no header"',
            'PROCPOST(1, "ANNA", "A | subject"): PRINT "posted "; HNO; " "; FAIL')
    # What the messages 1 to 4 are, a line for each that is there, and its body
    SHOW = ('FOR M = 1 TO 4: PROCFETCH(1, M)',
            'IF HNO > 0 THEN PRINT "#"; HNO; "/"; HA$; "/"; HS$; "/"; HL; "/"; BN(1)',
            'IF HNO > 0 AND BN(1) > 0 THEN FOR K = 1 TO BN(1): PRINT "["; BD$(1, K); "]": NEXT K',
            'NEXT M')
    WALL = "WALL.MSG"
    ANNA = "#{}/ANNA/A | subject/2/2\n[The first line.]\n[@1|9|no header]\n"

    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = tmp.name
        self.card = shutil.copy(CARD, tmp.name)

    def boot(self, keys: str, card: bool) -> Bbs:
        """test_board.py has the board's."""
        return Bbs(self.card if card else "", keys=keys)

    def put(self, data: bytes, name: str = "NICE/BBS/WALL.MSG") -> None:
        path = os.path.join(self.tmp, "file")
        with open(path, "wb") as f:
            f.write(data)
        subprocess.run(["mcopy", "-o", "-i", self.card, path, "::" + name], check=True)

    def wall(self) -> bytes:
        return subprocess.run(["mtype", "-i", self.card, "::NICE/BBS/WALL.MSG"],
                              check=True, capture_output=True).stdout

    def run_lines(self, *lines: str, settings: str = "", load: str = LOAD) -> str:
        """What the BBS prints from its start on, with lines for its main loop.
        With another load than from the card, it has no card."""
        keys = load + settings + "400 GOTO 20000\r"
        for k, line in enumerate(lines + ('PRINT "DONE"', "END")):
            keys += f"{20000 + 10 * k} {line}\r"
        with self.boot(keys + "RUN\r", load == LOAD) as bbs:
            self.assertTrue(bbs.wait("^DONE\nREADY"), bbs.console)
            return bbs.console.split("\nRUN\n", 1)[1]

    def test_post_and_read(self) -> None:
        out = self.run_lines(*self.POST, *self.POST, *self.SHOW)
        self.assertIn("Messages: 0\n", out)
        self.assertIn("posted 1 0\nposted 2 0\n" + self.ANNA.format(1) + self.ANNA.format(2) + "DONE", out)
        text = (r"@1\|{}\|" + self.TIME.replace("{4}", "{{4}}")
                + r"\|ANNA\|2\|33\|A \| subject\n The first line.\n @1\|9\|no header\n")
        self.assertRegex(self.wall().decode(), "^" + text.format(1) + text.format(2) + "$")
        # After a restart
        out = self.run_lines(*self.SHOW, *self.POST)
        self.assertNotIn("damaged", out)
        self.assertIn("Messages: 2\n", out)
        self.assertIn(self.ANNA.format(1) + self.ANNA.format(2) + "posted 3 0\n", out)
        self.assertRegex(self.wall().decode(),
                         "^" + text.format(1) + text.format(2) + text.format(3) + "$")

    def test_danish(self) -> None:
        """A byte a letter on the card, and an empty body and subject."""
        self.run_lines('BN(1) = 1: BD$(1, 1) = CHR$(230) + CHR$(248) + CHR$(229)',
                       'PROCPOST(1, "S" + CHR$(216) + "REN", CHR$(197))',
                       'BN(1) = 0: PROCPOST(1, "BO", "")')
        self.assertRegex(self.wall().decode("latin-1"),
                         rf"^@1\|1\|{self.TIME}\|SØREN\|1\|5\|Å\n æøå\n"
                         rf"@1\|2\|{self.TIME}\|BO\|0\|0\|\n$")
        self.assertIn("#1/SØREN/Å/1/1\n[æøå]\n#2/BO//0/0\nDONE", self.run_lines(*self.SHOW))

    def test_largest(self) -> None:
        self.run_lines('BN(1) = 20: FOR K = 1 TO 20: BD$(1, K) = STRING$(78, "x"): NEXT K',
                       'PROCPOST(1, STRING$(20, "N"), STRING$(78, "S"))', *self.POST)
        out = self.run_lines(*self.SHOW)
        self.assertNotIn("damaged", out)
        self.assertIn("/20/20\n" + ("[" + "x" * 78 + "]\n") * 20 + self.ANNA.format(2), out)

    def test_damaged(self) -> None:
        """Each message after a damage is found, and one posted after it too."""
        one = b"@1|1|2026-12-13 14:30:00|BO|1|7|one\n first\n"
        two = b"@1|2|2026-12-13 14:31:00|BO|1|8|two\n second\n"
        for name, wall, left, after in (
                ("count too small", one.replace(b"|7|", b"|3|") + two, 2, 1),
                ("count too large", one.replace(b"|7|", b"|9|") + two, 2, 1),
                ("count past the end", one.replace(b"|7|", b"|999999999|") + two, 2, 1),
                ("count no number", one.replace(b"|7|", b"|1E9999|") + two, 1, 0),
                ("number too high", one.replace(b"@1|1|", b"@1|5001|") + two, 1, 0),
                ("text first", b"junk\n@junk\n" + b"x" * 300 + b"\n" + one + two, 2, 0),
                ("text between", one + b"\0\xff@1|\n\n" + two, 2, 1),
                ("CR LF", (one + two).replace(b"\n", b"\r\n"), 2, 1),
                ("cut in a body", one + two[:-4], 2, 2),
                ("cut in a header", one + two[:20], 1, 1)):
            with self.subTest(name):
                self.put(wall)
                out = self.run_lines(*self.SHOW, *self.POST, "M = MTOP: PROCFETCH(1, M)", self.SHOW[1])
                self.assertIn(f"{self.WALL} is damaged after message {after}\n", out)
                self.assertIn(f"Messages: {left}\n", out)
                self.assertNotIn(" in ", out)
                if left == 2:
                    self.assertIn("#1/BO/one/1/1\n[first]\n#2/BO/two/1/1\n[sec", out)
                self.assertRegex(out, r"posted (\d) 0\n#\1/ANNA")
                self.assertTrue(self.wall().startswith(wall))
                self.assertIn(f"Messages: {left + 1}\n", self.run_lines())

    def test_no_such_message(self) -> None:
        """That is no failure, on an empty wall either."""
        show = 'PROCFETCH(1, M): PRINT "read "; HNO; " "; FAIL; " "; BN(1)'
        loop = ("FOR M = -1 TO 2", show, "NEXT M")
        self.assertIn("Port 2323, Q stops the server\n" + "read 0 0 0\n" * 4 + "DONE", self.run_lines(*loop))
        self.put(b"@1|1|t|BO|0|0|one\n@1|3|t|BO|0|0|three\n")
        self.assertIn("read 0 0 0\nread 0 0 0\nread 1 0 0\nread 0 0 0\nDONE", self.run_lines(*loop))

    def test_last_record_counts(self) -> None:
        self.put(b"@1|1|t|BO|0|0|old\n@1|3|t|BO|0|0|three\n@1|1|t|BO|0|0|new\n")
        out = self.run_lines(*self.SHOW)
        self.assertIn("Messages: 2\n", out)
        self.assertIn("#1/BO/new/0/0\n#3/BO/three/0/0\nDONE", out)

    def test_wall_full(self) -> None:
        out = self.run_lines(*self.POST, *self.POST, settings="195 NMAX = 1\r")
        self.assertIn(f"posted 1 0\n{self.WALL} is full\nposted 0 1\n", out)
        self.assertEqual(self.wall().count(b"ANNA"), 1)

    def test_card_full(self) -> None:
        """A post that does not fit fails, and the one before it is still there."""
        self.run_lines(*self.POST)
        mdir = subprocess.run(["mdir", "-i", self.card, "::"], check=True, capture_output=True).stdout
        free = mdir.split(b"bytes free")[0].split(b"\n")[-1].replace(b" ", b"")
        self.put(b"\0" * int(free), "ROOM")
        out = self.run_lines('BN(1) = 20: FOR K = 1 TO 20: BD$(1, K) = STRING$(78, "x"): NEXT K',
                             'PROCPOST(1, "ANNA", "long"): PRINT "posted "; HNO; " "; FAIL',
                             *self.SHOW)
        self.assertIn("File error 30", out)
        self.assertIn("posted 0 1\n", out)
        self.assertIn(self.ANNA.format(1), out)

    def test_no_card(self) -> None:
        """Each use of the store fails, and the BBS goes on."""
        with open(SOURCE, encoding="ascii") as f:
            load = 'IP "10.0.0.9"\r' + f.read().replace("\n", "\r")
        out = self.run_lines(*self.POST, 'PROCHEAD(1): PRINT "read "; HNO; " "; FAIL', load=load)
        self.assertIn("The messages cannot be read\nPort 2323", out)
        self.assertIn("posted 0 1\n", out)
        self.assertIn("read 0 1\n", out)


def main(argv: List[str]) -> None:
    global CARD
    if len(argv) < 2:
        sys.exit(__doc__)
    CARD = argv.pop(1)
    unittest.main(argv=argv)


if __name__ == "__main__":
    main(sys.argv)
