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
BANNER = b"\xff\xfd\0\r\nNICE BBS V0.1\r\nA bulletin board in BASIC on a MEGA65\r\n\r\nYour name: "
# As KEYS, with lines that change the settings between the LOAD and the RUN
LOAD = 'IP "10.0.0.9"\rLOAD "BBS/BBS"\r'
# A line that sends each line of the caller back as it was understood, for the
# tests of the terminal, in place of the session
ECHO = LOAD + "3155 PROCSEND(N, A$ + NL$): ENDPROC\r"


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


class Gone(Script):
    """A peer that is gone after the banner, with no FIN."""

    def on_segment(self, c: Conn, s: Segment) -> bool:
        return c.received != BANNER


class Server(unittest.TestCase):
    """Starts the BBS, and calls it."""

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

    def connect(self, bbs: Bbs) -> socket.socket:
        """The board refuses a caller until its channel listens, which it
        does a moment after it printed its port, or after the last caller."""
        end = time.monotonic() + 10
        while True:
            try:
                s = socket.create_connection((bbs.host, bbs.port), timeout=10)
                self.addCleanup(s.close)
                return s
            except ConnectionRefusedError:
                if time.monotonic() > end:
                    raise
                time.sleep(0.01)

    def call(self, bbs: Bbs) -> socket.socket:
        """A caller who got the banner; the channel may take a moment to listen."""
        end = time.monotonic() + 10
        while True:
            s = self.connect(bbs)
            try:
                banner = get(s, len(BANNER))
            except ConnectionResetError:
                banner = b""
            if banner or time.monotonic() > end:
                self.assertEqual(banner, BANNER, bbs.console)
                return s
            s.close()
            time.sleep(0.05)


class TestBbs(Server):
    def start(self, keys: str = ECHO + "RUN\r", ready: str = "^Port 2323, ") -> Bbs:
        return super().start(keys, ready)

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
        bbs = self.start(ECHO + "100 VER$ = STRING$(200, CHR$(248))\rRUN\r")
        s = self.connect(bbs)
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
        bbs = self.start(ECHO + "130 TCLOSE = 1E6\rRUN\r")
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


class TestSession(Server):
    """What a caller of the whole BBS sees."""

    DATE = r"\d{4}-\d\d-\d\d \d\d:\d\d"
    WALL = "WALL.MSG"
    BAD = "The messages cannot be read now.\r\n"

    def ask(self, s: socket.socket, line: str, prompt: str = "\r\n> ") -> str:
        """The answer to line, up to the prompt, which is left out."""
        s.sendall(line.encode() + b"\r\n")
        return self.until(s, prompt)

    def until(self, s: socket.socket, prompt: str) -> str:
        data = b""
        while not data.endswith(prompt.encode()):
            part = s.recv(4096)
            self.assertTrue(part, data)
            data += part
        return data.decode()[:-len(prompt)]

    def rest(self, s: socket.socket) -> str:
        """All up to the end of the connection."""
        return get(s, 1 << 20).decode()

    def login(self, bbs: Bbs, name: str = "anna") -> socket.socket:
        s = self.call(bbs)
        self.assertIn(f"Welcome, {name.upper()}. ", self.ask(s, name))
        return s

    def post(self, s: socket.socket, subject: str, *body: str) -> str:
        self.ask(s, "p", "Subject: ")
        self.ask(s, subject, " 1: ")
        for k, line in enumerate(body, 2):
            self.ask(s, line, f"{k:2}: ")
        return self.ask(s, ".")

    def no_card(self, *lines: str) -> str:
        """The keys for a run whose every scan of the card fails."""
        return LOAD + '7040 F$ = DIR$("NONE", WALL$)\r' + "".join(x + "\r" for x in lines) + "RUN\r"

    def test_session(self) -> None:
        """The draft of PLAN.md."""
        bbs = self.start()
        s = self.call(bbs)
        self.assertEqual(self.ask(s, " søren "), "Welcome, SØREN. There are 0 messages. Type ? for help.\r\n")
        self.assertEqual(self.ask(s, "?"),
                         "L     List the latest 20 messages\r\nR n   Read message n\r\n"
                         "P     Post a message\r\n?     This help\r\nQ     Quit\r\n")
        self.assertEqual(self.ask(s, "l"), "There are no messages yet. P posts one.\r\n")
        self.assertEqual(self.ask(s, "p", "Subject: "), "")
        self.assertEqual(self.ask(s, "Blåbærgrød | æøåÆØÅ", " 1: "),
                         "Up to 20 lines. A line with only . ends the message, /A drops it.\r\n")
        self.assertEqual(self.ask(s, "også æøåÆØÅ", " 2: "), "")
        self.assertEqual(self.ask(s, "", " 3: "), "")
        self.assertEqual(self.ask(s, "@1|9|no header", " 4: "), "")
        self.assertEqual(self.ask(s, "."), "Message 1 is posted.\r\n")
        self.assertEqual(self.post(s, "two"), "Message 2 is posted.\r\n")
        self.assertRegex(self.ask(s, "L"),
                         "^  No  Date              Author            Subject\r\n"
                         f"   2  {self.DATE}  SØREN             two\r\n"
                         rf"   1  {self.DATE}  SØREN             Blåbærgrød \| æøåÆØÅ\r\n$")
        text = (rf"^Message 1, by SØREN, {self.DATE}\r\nSubject: Blåbærgrød \| æøåÆØÅ\r\n\r\n"
                r"også æøåÆØÅ\r\n\r\n@1\|9\|no header\r\n$")
        for line in ("r 1", "R1", " r  1 "):
            self.assertRegex(self.ask(s, line), text)
        for line, answer in (("r 99", "There is no message 99.\r\n"),
                             ("r 0", "There is no message 0.\r\n"),
                             ("r 999999999", "There is no message 999999999.\r\n"),
                             ("r", "R needs the number of a message, as in R 1.\r\n"),
                             ("r -1", "R needs the number of a message, as in R 1.\r\n"),
                             ("list", "There is no such command. Type ? for help.\r\n"),
                             ("", "")):
            self.assertEqual(self.ask(s, line), answer)
        s.sendall(b"q\r\n")
        self.assertEqual(self.rest(s), "Goodbye, SØREN.\r\n")
        s.close()
        for event in ("logged in as SØREN", "posted message 2", "read message 1", "quit"):
            self.assertTrue(bbs.wait(f"  {event}$"), bbs.console)
        self.assertNotIn(" in ", bbs.console.split("Port 2323")[1].replace("logged in as", ""))
        self.assertEqual(self.ask(self.call(bbs), "bo"), "Welcome, BO. There are 2 messages. Type ? for help.\r\n")

    def test_names(self) -> None:
        bbs = self.start()
        s = self.call(bbs)
        for name in ("a|b", "x" * 17, "a×b", "a÷b", "<b>", "x" * 1000, "€"):
            self.assertEqual(self.ask(s, name, "Your name: "),
                             "A name has up to 16 letters, digits, blanks, and . - _ '\r\n", name)
        self.assertEqual(self.ask(s, "  ", "Your name: "), "")
        self.assertIn("Welcome, J.-P. O'ÆØ_ÿ 16. ", self.ask(s, "j.-p. o'æø_ÿ 16"))

    def test_list(self) -> None:
        """The latest 20 of 25, in rows of up to 79 characters, and all in one segment."""
        bbs = self.start()
        s = self.login(bbs, "n" * 16)
        for k in range(1, 26):
            self.assertEqual(self.post(s, f"{k} " + "s" * 70), f"Message {k} is posted.\r\n")
        rows = self.ask(s, "l").split("\r\n")
        self.assertEqual([int(row.split()[0]) for row in rows[1:-1]], list(range(25, 5, -1)))
        self.assertEqual({len(row) for row in rows[1:-1]}, {79})

    def test_post_limits(self) -> None:
        """The 20th line ends a message, and /A and an empty subject drop it."""
        s = self.login(self.start())
        self.ask(s, "p", "Subject: ")
        self.assertEqual(self.ask(s, ""), "The message is dropped.\r\n")
        self.ask(s, "p", "Subject: ")
        self.ask(s, "gone", " 1: ")
        self.ask(s, "text", " 2: ")
        self.assertEqual(self.ask(s, "/a"), "The message is dropped.\r\n")
        self.ask(s, "p", "Subject: ")
        self.ask(s, "x" * 100, " 1: ")
        lines = [f"{k} ".ljust(78, "ø") for k in range(1, 21)]
        for k, line in enumerate(lines[:19], 2):
            self.ask(s, line + "more", f"{k:2}: ")
        self.assertEqual(self.ask(s, lines[19]), "Message 1 is posted.\r\n")
        out = self.ask(s, "r1")
        self.assertIn("Subject: " + "x" * 78 + "\r\n\r\n" + "\r\n".join(lines) + "\r\n", out)

    def test_leaves_in_a_post(self) -> None:
        bbs = self.start()
        s = self.login(bbs)
        self.ask(s, "p", "Subject: ")
        self.ask(s, "half", " 1: ")
        self.ask(s, "text", " 2: ")
        s.close()
        self.assertTrue(bbs.wait("hung up$"), bbs.console)
        self.assertEqual(self.ask(self.call(bbs), "bo"), "Welcome, BO. There are 0 messages. Type ? for help.\r\n")

    def test_all_at_once(self) -> None:
        """A session in one segment, whose FIN comes with it, and what is
        sent after Q, which has no answer."""
        bbs = self.start()
        s = self.call(bbs)
        s.sendall(b"bo\np\none\ntext\n.\nr 1\nq\nl\nr 1\n")
        s.shutdown(socket.SHUT_WR)
        self.assertRegex(self.rest(s), r"(?s)Message 1 is posted\..*\r\ntext\r\n\r\n> Goodbye, BO\.\r\n$")
        self.call(bbs)

    def test_idle(self) -> None:
        """Input of any kind counts, and half a line too."""
        bbs = self.start(LOAD + "198 IDLE = 0.025\rRUN\r")
        s = self.login(bbs)
        for _ in range(5):
            time.sleep(0.7)
            s.sendall(b"x")
        self.assertEqual(self.rest(s), "\r\nYou were idle for too long. Goodbye.\r\n")
        s.close()
        self.assertTrue(bbs.wait("  idle for 0.025 minutes, logged off$"), bbs.console)
        self.call(bbs)

    def test_gone(self) -> None:
        """A peer that vanished is logged off as an idle one, and then reset."""
        bbs = self.start(LOAD + "198 IDLE = 0.02\r130 TCLOSE = 1E6\rRUN\r")
        bbs.connect(Gone())
        self.assertTrue(bbs.wait("logged off$"), bbs.console)
        self.assertTrue(bbs.wait("gone, reset$"), bbs.console)
        self.call(bbs)

    def test_wall_full(self) -> None:
        s = self.login(self.start(LOAD + "195 NMAX = 1\rRUN\r"))
        self.post(s, "one")
        self.assertEqual(self.ask(s, "p"), "The wall is full.\r\n")

    def test_card_fails(self) -> None:
        """The caller is told so, and the server goes on."""
        s = self.call(self.start(self.no_card()))
        self.assertEqual(self.ask(s, "bo"), "Welcome, BO. " + self.BAD)
        for line in ("l", "r 1", "p"):
            self.assertEqual(self.ask(s, line), self.BAD)

    def test_card_back(self) -> None:
        """A failure in a post keeps its text, also of 20 lines, and . tries
        again. Lines put into the program move the wall to where it is not."""
        bbs = self.start(LOAD + '4075 IF C$ = "X" THEN WALL$ = "NONE/X": ENDPROC\r'
                         '5375 IF C$ = "FAIL" THEN WALL$ = "NONE/X"\r'
                         '5365 IF C$ = "BACK" THEN WALL$ = "' + self.WALL + '": ENDPROC\rRUN\r')
        s = self.login(bbs)
        self.post(s, "first")
        self.ask(s, "p", "Subject: ")
        self.ask(s, "kept", " 1: ")
        for k in range(2, 21):
            self.ask(s, f"line {k - 1}", f"{k:2}: ")
        sorry = "The message cannot be saved now. A . tries again, /A drops it.\r\n"
        self.assertEqual(self.ask(s, "fail", ". or /A: "), sorry)
        self.assertEqual(self.ask(s, ".", ". or /A: "), sorry)
        self.assertEqual(self.ask(s, "more", ". or /A: "), "")
        self.assertEqual(self.ask(s, "back", ". or /A: "), "")
        self.assertEqual(self.ask(s, "."), "Message 2 is posted.\r\n")
        self.assertIn("\r\nline 1\r\n", self.ask(s, "r 2"))
        self.assertEqual(self.ask(s, "x"), "")
        self.assertEqual(self.ask(s, "r 2"), self.BAD)

    def test_errors_lose_no_frames(self) -> None:
        """200 commands, each with an error in the procedures of the store."""
        bbs = self.start(self.no_card("294 EMAX = 1E9: ETIME = 1E7: EC = 0: ET = 0"))
        s = self.call(bbs)
        self.ask(s, "bo")
        for _ in range(200):
            self.assertEqual(self.ask(s, "r 1"), self.BAD)
        self.assertTrue(bbs.wait(r" in 7\d+$", count=200), bbs.console)

    def test_too_many_errors(self) -> None:
        """They start the server again, which drops the caller."""
        bbs = self.start(self.no_card("294 EMAX = 20: ETIME = 1E9: EC = 0: ET = 0"))
        s = self.call(bbs)
        self.ask(s, "bo")
        s.sendall(b"r 1\r\n" * 30)
        with self.assertRaises(ConnectionResetError):
            self.rest(s)
        self.assertTrue(bbs.wait("^Too many errors, the server starts again\nNICE BBS V0.1$"), bbs.console)
        self.assertTrue(bbs.wait("^Port 2323, ", count=2), bbs.console)
        self.login(bbs)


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
