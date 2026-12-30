#!/usr/bin/env python3
"""Run src/server.bas in niceemu, and call it through tools/bridge.py.

Usage: tests/test_bbs.py CARD

Each test has a copy of CARD, the image that "make card" makes, and a run
of the BBS of its own. Only the Python standard library is used.
"""

import hashlib
import os
import pty
import random
import re
import select
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import time
import unittest
from typing import List, Set, cast

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))
from bridge import KEYS, LOAD, LOAD_SCREEN, PAUSE, SCREEN, Bbs, LinkedBbs  # noqa: E402
from format import listed  # noqa: E402
from places import layers, readme  # noqa: E402
from lib.tcppeer import Conn, Script, Segment  # noqa: E402

CARD = ""
SOURCE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "src", "server.bas")
# It starts with DO BINARY, for the letters that GNU telnet would drop, and
# offers the echo of the BBS with WILL ECHO and WILL SGA
WARN = b"Telnet sends your password in the clear: use one that you have nowhere else.\r\n"
BANNER = (b"\xff\xfd\0\xff\xfb\x01\xff\xfb\x03\r\nNICE BBS V0.7\r\nA bulletin board in BASIC on a MEGA65\r\n" + WARN
          + b"\r\nYour name: ")
FULL = b"\r\nThe board is full, with %s. Please try again later.\r\n"
MANY = "\r\nToo many connections from your address. Please try again in a minute.\r\n"
SAME = "\r\nThere are %d callers from your address already. Please try again later.\r\n"
# A line that sends each line of the caller back as it was understood, for the
# tests of the terminal, in place of the session
# The seconds for a LOAD and what is typed after it, which take 6 on a quiet PC
START = 90
# The same for a program that is typed, which takes 70 s on a quiet PC
TYPED = 2 * START
# One iteration of the password's hash, so that a login takes no time
FAST = "@SET ITER = 1\r"
# Every caller of the bridge has one address, which may then have all the sessions,
# and connect, register, and post as often as the tests do
OPEN = {"ASES": 3, "ACON": 1000, "AWRONG": 1000, "AREG": 1000, "DREG": 1000, "UPOST": 1000}
PASSWORD = "secret password"
# What a new caller sends to register, all at once
REGISTER = f"y\r\n{PASSWORD}\r\n{PASSWORD}\r\n".encode()
ONE = "@SET NCH = 1\r"                   # one caller at a time, so always channel 1
ECHO = LOAD + "@LINE PROCSEND(N, A$ + NL$): ENDPROC\r"


def part(cases: tuple) -> tuple:
    """The cases of a test, or with PART=K/N in the environment the Kth of N
    parts of them, so that tests/parallel.py can run the parts side by side."""
    if "PART" not in os.environ:
        return cases
    k, n = map(int, os.environ["PART"].split("/"))
    return cases[k - 1::n]


def plain(data: bytes) -> str:
    """The text without telnet's options."""
    return re.sub(rb"\xff[\xfb-\xfe].", b"", data, flags=re.S).decode()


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


class GoneWhenFull(Script):
    """A peer that is gone once it was told that the board is full."""

    def on_segment(self, c: Conn, s: Segment) -> bool:
        return b"The board is full" not in c.received


class Stuck(Script):
    """A peer that sends lines at once, and whose window is 0 from when it
    got the text mark until open."""

    window = 1024

    def __init__(self, lines: bytes, mark: bytes) -> None:
        self.lines, self.mark = lines, mark

    def on_open(self, c: Conn) -> None:
        c.send(self.lines)

    def on_data(self, c: Conn, data: bytes) -> None:
        if self.mark and self.mark in c.received:
            c.window = 0
            c.ack_now()

    def open(self, bbs: Bbs, c: Conn) -> None:
        with bbs.peer.lock:
            self.mark = b""
            c.window = 8192
            c.ack_now()


class Says(Script):
    """A caller who sends its lines once it is connected."""

    def __init__(self, lines: bytes) -> None:
        self.lines = lines

    def on_open(self, c: Conn) -> None:
        c.send(self.lines)


class Half(Script):
    """A caller whose handshake is never done: it sends its SYN until it has
    a SYN-ACK, and no ACK, and no SYN after that."""

    def on_synack(self, c: Conn, s: Segment) -> bool:
        self.syn_retry = 1000.0
        return False


class Opens(Script):
    """A caller who resets the connection once it is open."""

    def on_open(self, c: Conn) -> None:
        c.rst()


class Server(unittest.TestCase):
    """Starts the BBS, and calls it."""

    kind = Bbs

    def start(self, keys: str = KEYS, ready: str = "^Port 2323, ") -> Bbs:
        bbs = self.boot(keys)
        self.assertTrue(bbs.wait(ready, START), bbs.console)
        return bbs

    def boot(self, keys: str) -> Bbs:
        """test_board.py has the board's."""
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.card = shutil.copy(CARD, tmp.name)
        bbs = self.kind(self.card, keys=self.fast(keys))
        self.addCleanup(bbs.close)
        return bbs

    def fast(self, keys: str) -> str:
        """The keys with FAST and the limits of OPEN, but those that a test sets itself."""
        if "ITER" not in keys:
            keys = keys.replace("RUN\r", FAST + "RUN\r", 1)
        limits = [f"{name} = {n}" for name, n in OPEN.items() if not re.search(rf"\b{name} =", keys)]
        if limits:
            keys = keys.replace("RUN\r", "@SET " + ": ".join(limits) + "\rRUN\r", 1)
        return keys

    def connect(self, bbs: Bbs) -> socket.socket:
        """The board refuses a caller until its channel listens, which it
        does a moment after it printed its port, or after the last caller.
        The board's own TCP may reset a connection that came too early."""
        end = time.monotonic() + 10
        while True:
            try:
                s = socket.create_connection((bbs.host, bbs.port), timeout=10)
                self.addCleanup(s.close)
                return s
            except (ConnectionRefusedError, ConnectionResetError):
                if time.monotonic() > end:
                    raise
                time.sleep(0.01)

    def call(self, bbs: Bbs) -> socket.socket:
        """A caller who got the banner. The channel may take a moment to
        listen, and the board is full until then."""
        end = time.monotonic() + 10
        while True:
            s = self.connect(bbs)
            try:
                banner = get(s, len(BANNER))
            except ConnectionResetError:
                banner = b""
            if banner and not banner.startswith(FULL[:20]) or time.monotonic() > end:
                self.assertEqual(banner, BANNER, bbs.console)
                return s
            s.close()
            time.sleep(0.05)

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
        return plain(data)[:-len(prompt)]

    def rest(self, s: socket.socket) -> str:
        """All up to the end of the connection."""
        return plain(get(s, 1 << 20))

    def enter(self, s: socket.socket, name: str, password: str = PASSWORD) -> str:
        """Logs in, or registers first. The answer up to the prompt."""
        s.sendall(name.encode() + b"\r\n")
        data = ""
        while not data.endswith(("Password: ", "(Y/N)? ")):
            part = s.recv(4096)
            self.assertTrue(part, data)
            data += plain(part)
        if data.endswith("(Y/N)? "):
            self.ask(s, "y", "Password: ")
            self.assertEqual(self.ask(s, password, "Again: "), "\r\n")
        answer = self.ask(s, password)
        self.assertTrue(answer.startswith("\r\n"), answer)
        return answer[2:]

    def login(self, bbs: Bbs, name: str = "anna") -> socket.socket:
        s = self.call(bbs)
        self.assertIn(f"Welcome, {name.upper()}. ", self.enter(s, name))
        return s

    def post(self, s: socket.socket, subject: str, *body: str) -> str:
        self.ask(s, "p", "Subject: ")
        self.ask(s, subject, " 1: ")
        for k, line in enumerate(body, 2):
            self.ask(s, line, f"{k:2}: ")
        return self.ask(s, ".")


class TestBbs(Server):
    """The terminal and the connections, on one channel, which each caller
    gets after the last one."""

    def start(self, keys: str = ECHO + ONE + "RUN\r", ready: str = "^Port 2323, ") -> Bbs:
        return super().start(keys, ready)

    def test_source_is_as_listed(self) -> None:
        with open(SOURCE, encoding="ascii") as f:
            self.assertEqual(f.read(), listed(CARD, SOURCE), "make format writes it so")

    def test_readme_has_the_lines(self) -> None:
        with open(os.path.join(os.path.dirname(os.path.dirname(SOURCE)), "README.md"), encoding="utf-8") as f:
            text = f.read()
        self.assertEqual(text, readme(text), "make renumber writes them so")

    def test_plan_has_the_layers(self) -> None:
        with open(os.path.join(os.path.dirname(os.path.dirname(SOURCE)), "PLAN.md"), encoding="utf-8") as f:
            text = f.read()
        self.assertEqual(text, layers(text), "make renumber writes them so")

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

    def test_echo(self) -> None:
        """After DO ECHO the BBS shows what is typed, as the line editor keeps
        it, and a new line at its end; after DONT ECHO no more."""
        s = self.call(self.start())
        s.sendall(b"\xff\xfd\x01")
        for data, shown, answer in ((b"ab\x7fc\r\n", b"ab\x08 \x08c", b"ac"),
                                    (b"\x08x\x1b[\r\0", b"x[", b"x["),
                                    ("søl\x08\r".encode(), "søl\x08 \x08".encode(), "sø".encode()),
                                    (b"y" * 80 + b"\n", b"y" * 78, b"y" * 78)):
            s.sendall(data)
            answer = shown + b"\r\n" + answer + b"\r\n"
            self.assertEqual(get(s, len(answer)), answer, data)
        s.sendall(b"\xff\xfe\x01")
        self.check(s, b"z\r\n", b"z\r\n")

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
        bbs = self.start(ECHO + "@SET VER$ = STRING$(200, CHR$(248))\rRUN\r")
        s = self.connect(bbs)
        banner = BANNER.replace(b"V0.7", "ø".encode() * 200)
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

    def test_many_answers(self) -> None:
        """Each TIMING-MARK of a full read has its answer."""
        s = self.call(self.start())
        s.sendall(b"\xff\xfd\x06" * 400 + b"x\r\n")
        self.assertEqual(get(s, 1203), b"\xff\xfc\x06" * 400 + b"x\r\n")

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
        self.assertTrue(bbs.wait("lost, reset by the caller$"), bbs.console)
        self.call(bbs)

    def test_vanished(self) -> None:
        """A peer that vanished in the close is reset after TCLOSE."""
        bbs = self.start(ECHO + ONE + "@SET TCLOSE = 1E6\rRUN\r")
        bbs.connect(Vanish())
        self.assertTrue(bbs.wait("gone, reset$"), bbs.console)
        self.call(bbs)

    def test_second_caller(self) -> None:
        """With NCH = 1 another caller is told so, and does no harm."""
        bbs = self.start()
        s = self.call(bbs)
        self.assertEqual(self.rest(self.connect(bbs)).encode(), FULL % b"1 caller")
        self.check(s, b"still here\r\n", b"still here\r\n")

    def test_ctrl_c_stops(self) -> None:
        """Whether BASIC takes it as its break, or the GET of the main loop. A
        break before the program's first statement has no line."""
        self.start(KEYS + "\x03", ready=r"^(The server is stopped|Break( in \d+\n.*)?)\nREADY\.$")

    def test_q_stops(self) -> None:
        self.start(KEYS + "q", ready=r"^The server is stopped\nREADY\.$")


class TestSession(Server):
    """What a caller of the whole BBS sees."""

    DATE = r"\d{4}-\d\d-\d\d \d\d:\d\d"
    WALL = "WALL.MSG"
    BAD = "The messages cannot be read now.\r\n"

    def no_card(self, *lines: str) -> str:
        """The keys for a run whose every scan of the card fails."""
        return LOAD + '@SCAN F$ = DIR$("NONE", WALL$)\r' + "".join(x + "\r" for x in lines) + "RUN\r"

    def test_session(self) -> None:
        """The draft of PLAN.md."""
        bbs = self.start()
        s = self.call(bbs)
        self.assertEqual(self.enter(s, " søren "), "Welcome, SØREN. There are 0 messages. Type ? for help.\r\n")
        self.assertEqual(self.ask(s, "?"),
                         "L     List the latest 20 messages\r\nL n   List from message n down\r\nR n   Read message n\r\n"
                         "P     Post a message\r\nA     Answer the message read last\r\nA n   Answer message n\r\nN     Read the next new message\r\nN *   Mark all messages here as seen\r\nF     List the forums\r\nF n   Go to forum n\r\nW     Who is on\r\nC     Change your password\r\n?     This help\r\nQ     Quit\r\n")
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
                             ("list", "L needs the number of a message, as in L 17.\r\n"),
                             ("", "")):
            self.assertEqual(self.ask(s, line), answer)
        s.sendall(b"q\r\n")
        self.assertEqual(self.rest(s), "Goodbye, SØREN.\r\n")
        s.close()
        for event in ("logged in as SØREN", "posted message 2", "read message 1", "quit"):
            self.assertTrue(bbs.wait(f"  {event}$"), bbs.console)
        self.assertNotIn(" in ", bbs.console.split("Port 2323")[1].replace("logged in as", ""))
        self.assertEqual(self.enter(self.call(bbs), "bo"), "Welcome, BO. There are 2 messages, 2 of them new. Type ? for help.\r\n")

    def test_replies(self) -> None:
        """A and A n, Re: once, the line that tells what is answered, and the log."""
        bbs = self.start()
        s = self.login(bbs)
        self.post(s, "Hello world", "first")
        self.assertEqual(self.ask(s, "a"), "No message was read yet. A n answers message n.\r\n")
        for line in ("a x", "a -1", "answer"):
            self.assertEqual(self.ask(s, line), "A needs the number of a message, as in A 17.\r\n")
        for line in ("a 9", "a 0"):
            self.assertEqual(self.ask(s, line), f"There is no message {line[2:]}.\r\n")
        self.ask(s, "r 1")
        self.assertEqual(self.ask(s, "a", " 1: "), "Answer to message 1: Re: Hello world\r\n"
                         "Up to 20 lines. A line with only . ends the message, /A drops it.\r\n")
        self.ask(s, "I agree", " 2: ")
        self.assertEqual(self.ask(s, "."), "Message 2 is posted.\r\n")
        self.assertTrue(bbs.wait("posted message 2, a reply to 1$"), bbs.console)
        self.assertRegex(self.ask(s, "r 2"), rf"^Message 2, by ANNA, {self.DATE}\r\nSubject: Re: Hello world\r\n"
                         r"Reply to message 1, by ANNA\r\n\r\nI agree\r\n$")
        self.assertIn("Answer to message 2: Re: Hello world\r\n", self.ask(s, "a", " 1: "))
        self.assertEqual(self.ask(s, "/a"), "The message is dropped.\r\n")
        self.ask(s, "a 1", " 1: ")
        self.assertEqual(self.ask(s, "/a"), "The message is dropped.\r\n")
        self.post(s, "plain")           # after a dropped reply
        self.assertNotIn("Reply", self.ask(s, "r 3"))
        self.post(s, "x" * 78)
        self.assertIn(f"Answer to message 4: Re: {'x' * 74}\r\n", self.ask(s, "a 4", " 1: "))
        self.assertEqual(self.ask(s, "."), "Message 5 is posted.\r\n")
        self.assertIn(f"Subject: Re: {'x' * 74}\r\nReply to message 4, by ANNA\r\n", self.ask(s, "r 5"))
        self.post(s, "RE: shout")
        self.assertIn("Answer to message 6: RE: shout\r\n", self.ask(s, "a 6", " 1: "))
        self.ask(s, "/a")
        self.assertRegex(self.ask(s, "l"), r"\r\n   2  \S+ \S+  ANNA +Re: Hello world\r\n")
        self.assertNotRegex(bbs.console, r" in \d+$")

    def test_reply_to_deleted(self) -> None:
        """It tells the number alone, and that message cannot be answered."""
        bbs = self.start(LOAD + '@START APPEND#1, WALL$: PRINT#1, "@1|1|t|BO|1|3|one": PRINT#1, " x"\r'
                         '@START PRINT#1, "@2|2|t|BO|1|4|1|Re: one": PRINT#1, " ok"\r'
                         '@START PRINT#1, "@2|3|t|BO|1|4|2|Re: one": PRINT#1, " so"\r'
                         '@START PRINT#1, "@1|1|t|BO|0|0|": DCLOSE#1\rRUN\r')
        s = self.login(bbs)
        self.assertEqual(self.ask(s, "r 2"), "Message 2, by BO, t\r\nSubject: Re: one\r\nReply to message 1\r\n\r\nok\r\n")
        self.assertIn("Reply to message 2, by BO\r\n", self.ask(s, "r 3"))
        self.assertEqual(self.ask(s, "a 1"), "There is no message 1.\r\n")
        self.ask(s, "r 2")
        self.assertIn("Answer to message 2: Re: one\r\n", self.ask(s, "a", " 1: "))
        self.assertEqual(self.ask(s, "."), "Message 4 is posted.\r\n")

    def test_names(self) -> None:
        bbs = self.start()
        s = self.call(bbs)
        for name in ("a|b", "x" * 17, "a×b", "a÷b", "<b>", "x" * 1000, "€"):
            self.assertEqual(self.ask(s, name, "Your name: "),
                             "A name has up to 16 letters, digits, blanks, and . - _ '\r\n", name)
        self.assertEqual(self.ask(s, "  ", "Your name: "), "")
        self.assertIn("Welcome, J.-P. O'ÆØ_ÿ 16. ", self.enter(s, "j.-p. o'æø_ÿ 16"))

    def test_list(self) -> None:
        """The latest 20 of 25, in rows of up to 79 characters, and all in one segment."""
        bbs = self.start()
        s = self.login(bbs, "n" * 16)
        for k in range(1, 26):
            self.assertEqual(self.post(s, f"{k} " + "s" * 70), f"Message {k} is posted.\r\n")
        rows = self.ask(s, "l").split("\r\n")
        self.assertEqual([int(row.split()[0]) for row in rows[1:-2]], list(range(25, 5, -1)))
        self.assertEqual({len(row) for row in rows[1:-2]}, {79})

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
        self.assertEqual(self.enter(self.call(bbs), "bo"), "Welcome, BO. There are 0 messages. Type ? for help.\r\n")

    def test_all_at_once(self) -> None:
        """A session in one segment, whose FIN comes with it, and what is
        sent after Q, which has no answer."""
        bbs = self.start()
        s = self.call(bbs)
        s.sendall(b"bo\n" + REGISTER + b"p\none\ntext\n.\nr 1\nq\nl\nr 1\n")
        s.shutdown(socket.SHUT_WR)
        self.assertRegex(self.rest(s), r"(?s)Message 1 is posted\..*\r\ntext\r\n\r\n> Goodbye, BO\.\r\n$")
        self.call(bbs)

    def test_idle(self) -> None:
        """Input of any kind counts, and half a line too."""
        bbs = self.start(LOAD + "@SET IDLE = 0.025\rRUN\r")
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
        bbs = self.start(LOAD + ONE + "@SET IDLE = 0.02\r@SET TCLOSE = 1E6\rRUN\r")
        bbs.connect(Gone())
        self.assertTrue(bbs.wait("logged off$"), bbs.console)
        self.assertTrue(bbs.wait("gone, reset$"), bbs.console)
        self.call(bbs)

    def test_wall_full(self) -> None:
        s = self.login(self.start(LOAD + "@SET NMAX = 1\rRUN\r"))
        self.post(s, "one")
        self.assertEqual(self.ask(s, "p"), "The wall is full.\r\n")

    def test_card_fails(self) -> None:
        """The caller is told so, and the server goes on."""
        s = self.call(self.start(self.no_card()))
        self.assertEqual(self.enter(s, "bo"), "Welcome, BO. " + self.BAD)
        for line in ("l", "r 1", "p"):
            self.assertEqual(self.ask(s, line), self.BAD)

    def test_card_back(self) -> None:
        """A failure in a post keeps its text, also of 20 lines, and . tries
        again. Lines put into the program move the wall to where it is not."""
        bbs = self.start(LOAD + '@COMMAND IF C$ = "X" THEN WALL$ = "NONE/X": ENDPROC\r'
                         '@BODYLINE IF C$ = "FAIL" THEN WALL$ = "NONE/X"\r'
                         '@BODY IF C$ = "BACK" THEN WALL$ = "' + self.WALL + '": ENDPROC\rRUN\r')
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
        bbs = self.start(self.no_card("@EMAX EMAX = 1E9: ETIME = 1E7: EC = 0: ET = 0"))
        s = self.call(bbs)
        self.enter(s, "bo")
        for _ in range(200):
            self.assertEqual(self.ask(s, "r 1"), self.BAD)
        self.assertTrue(bbs.wait(r" in \d+$", count=200), bbs.console)

    def test_too_many_errors(self) -> None:
        """They start the server again, which drops the caller."""
        bbs = self.start(self.no_card("@EMAX EMAX = 20: ETIME = 1E9: EC = 0: ET = 0"))
        s = self.call(bbs)
        self.enter(s, "bo")
        s.sendall(b"r 1\r\n" * 30)
        with self.assertRaises(ConnectionResetError):
            self.rest(s)
        self.assertTrue(bbs.wait("^Too many errors, the server starts again\nNICE BBS V0.7$"), bbs.console)
        self.assertTrue(bbs.wait("^Port 2323, ", count=2), bbs.console)
        self.login(bbs)


class TestCallers(Server):
    """Three callers at once."""

    def callers(self, bbs: Bbs) -> List[socket.socket]:
        return [self.login(bbs, name) for name in ("anna", "bo", "carl")]

    def test_in_turn(self) -> None:
        """Each gets the answers to its own commands, and no more."""
        bbs = self.start()
        callers = self.callers(bbs)
        for n in (1, 2, 3):
            self.assertTrue(bbs.wait(rf"  {n}  \S+ +connected$"), bbs.console)
        for k, s in enumerate(callers, 1):
            self.assertEqual(self.post(s, f"subject {k}", f"text {k}"), f"Message {k} is posted.\r\n")
        for _ in range(3):
            for k, s in enumerate(callers, 1):
                s.sendall(b"r %d\r\n" % k)
            for k, s in enumerate(callers, 1):
                self.assertRegex(self.until(s, "\r\n> "),
                                 rf"^Message {k}, by .*\r\nSubject: subject {k}\r\n\r\ntext {k}\r\n$")
        for s in callers:
            self.assertEqual(self.ask(s, "l").count("  subject "), 3)
        callers[1].sendall(b"q\r\n")
        self.assertEqual(self.rest(callers[1]), "Goodbye, BO.\r\n")
        callers[1].close()
        for s in (callers[0], callers[2], self.login(bbs, "dora")):
            self.assertIn("text 2", self.ask(s, "r 2"))
        self.assertNotRegex(bbs.console, r" in \d+$")

    def test_full(self) -> None:
        """A fourth caller is told so, also one who types at once, and gets
        in after another has left. The log tells of the first of a minute."""
        bbs = self.start()
        callers = self.callers(bbs)
        away = r"  4  \S+ +turned away, the board is full$"
        for k in range(1, 6):
            s = self.connect(bbs)
            s.sendall(b"dora\r\nl\r\n" * (k % 2))
            self.assertEqual(self.rest(s).encode(), FULL % b"3 callers")
            s.close()
            self.assertTrue(bbs.wait(away), bbs.console)
            time.sleep(0.2)             # until the channel listens again
        self.assertEqual(len(re.findall(away, bbs.console, re.M)), 1, bbs.console)
        callers[1].sendall(b"q\r\n")
        self.rest(callers[1])
        callers[1].close()
        self.assertIn("Welcome, DORA. ", self.enter(self.call(bbs), "dora"))
        self.assertEqual(self.rest(self.connect(bbs)).encode(), FULL % b"3 callers")
        for s in (callers[0], callers[2]):
            self.assertEqual(self.ask(s, "r 1"), "There is no message 1.\r\n")
        self.assertNotRegex(bbs.console, r" in \d+$")

    def test_full_and_gone(self) -> None:
        """One who vanishes then holds the fourth channel up to RCLOSE, with
        no line in the log, as it may be one of a flood."""
        bbs = self.start(LOAD + "@SET RCLOSE = 2E6\rRUN\r")
        self.callers(bbs)
        c = bbs.connect(GoneWhenFull())
        end = time.monotonic() + 10
        while b"The board is full" not in c.received:
            self.assertLess(time.monotonic(), end, bbs.console)
            time.sleep(0.02)
        start = time.monotonic()
        while True:
            s = self.connect(bbs)
            try:
                if self.rest(s).encode() == FULL % b"3 callers":
                    break
            except ConnectionResetError:
                pass
            s.close()
            self.assertLess(time.monotonic() - start, 5, bbs.console)
            time.sleep(0.1)
        self.assertGreater(time.monotonic() - start, 1.5)
        self.assertNotIn("gone, reset", bbs.console)

    def test_not_full(self) -> None:
        """50 callers one after another while two others are on: there is room
        for each, on whichever channel it comes."""
        bbs = self.start()
        self.login(bbs)
        self.login(bbs, "bo")
        for k in range(1, 51):
            s = self.connect(bbs)
            self.assertEqual(get(s, len(BANNER)), BANNER, bbs.console)
            s.close()
            self.assertTrue(bbs.wait("hung up$", count=k), bbs.console)
            time.sleep(0.05)            # until the channel listens again
        self.assertNotIn("turned away", bbs.console)

    def test_pages_then_hang_up(self) -> None:
        """Many commands in one segment, the FIN behind them: every answer,
        in order, while another caller is served."""
        bbs = self.start()
        a, b = self.login(bbs), self.login(bbs, "bo")
        self.post(a, "long", *["x" * 78] * 10)
        page = self.ask(b, "r 1")
        a.sendall(b"r 1\r\nr 99\r\n" * 10)
        a.shutdown(socket.SHUT_WR)
        self.assertEqual(self.ask(b, "r 1"), page)
        self.assertEqual(self.rest(a), (page + "\r\n> There is no message 99.\r\n\r\n> ") * 10)
        self.assertTrue(bbs.wait("hung up$"), bbs.console)

    def test_who(self) -> None:
        """Those with a name, the asker too, and no addresses."""
        bbs = self.start()
        head = "Name              Since     Idle   State\r\n"
        row = r"{:16}  \d\d:\d\d:\d\d  {}   {}\r\n"
        a = self.login(bbs, "søren")
        self.assertRegex(self.ask(a, "w"), f"^{head}{row.format('SØREN', '0:00', 'menu')}$")
        b = self.login(bbs, "a name of 16 chr")
        c = self.call(bbs)              # with no name yet
        self.ask(b, "p", "Subject: ")
        time.sleep(2)
        rows = (f"^{head}" + row.format("SØREN", "0:00", "menu")
                + row.format("A NAME OF 16 CHR", "0:0[2-4]", "writing"))
        self.assertRegex(self.ask(a, "W"), rows + "$")
        self.ask(b, "half", " 1: ")
        self.enter(c, "bo")
        self.assertRegex(self.ask(c, "w"), head + row.format("SØREN", r"0:0\d", "menu")
                         + row.format("A NAME OF 16 CHR", r"0:0\d", "writing") + row.format("BO", "0:00", "menu") + "$")
        b.close()
        self.assertTrue(bbs.wait("hung up$"), bbs.console)
        self.assertNotIn("A NAME", self.ask(a, "w"))
        self.assertNotRegex(bbs.console, r" in \d+$")

    def test_posts_at_once(self) -> None:
        """Their lines come in turn, and the first to end its post has the
        lower number."""
        bbs = self.start()
        callers = self.callers(bbs)
        for k, s in enumerate(callers):
            self.ask(s, "p", "Subject: ")
            self.ask(s, f"subject {k}", " 1: ")
        for line in range(1, 19):
            for k, s in enumerate(callers):
                self.ask(s, f"line {line} of {k}", f"{line + 1:2}: ")
        for number, k in enumerate((2, 0, 1), 1):
            self.assertEqual(self.ask(callers[k], "."), f"Message {number} is posted.\r\n")
        for number, (k, name) in enumerate(((2, "CARL"), (0, "ANNA"), (1, "BO")), 1):
            text = self.ask(callers[0], f"r {number}").split("\r\n")
            self.assertTrue(text[0].startswith(f"Message {number}, by {name}, "), text)
            self.assertEqual(text[1:], [f"Subject: subject {k}", ""]
                             + [f"line {line} of {k}" for line in range(1, 19)] + [""])

    def test_split(self) -> None:
        """Half a line, letter, or option waits while the others send theirs."""
        bbs = self.start(ECHO + "RUN\r")
        callers = [self.call(bbs) for _ in range(3)]
        for first, last, answer in ((b"ab", b"cd\r\n", b"abcd\r\n"),
                                    (b"\xc3", b"\xb8\r\n", b"\xc3\xb8\r\n"),
                                    (b"\xff", b"\xfb\x01x\r\n", b"x\r\n"),
                                    (b"\xff\xfa\x18", b"y\xff\xf0z\r\n", b"z\r\n"),
                                    (b"a\r", b"\nb\r\n", b"a\r\nb\r\n")):
            for s in callers:
                s.sendall(first)
                time.sleep(0.1)
            for s in reversed(callers):
                s.sendall(last)
                self.assertEqual(get(s, len(answer)), answer)

    def test_idle(self) -> None:
        """The one who is idle is logged off, and the others are not."""
        bbs = self.start(LOAD + "@SET IDLE = 0.05\rRUN\r")
        callers = self.callers(bbs)
        for _ in range(8):
            time.sleep(0.5)
            for s in (callers[0], callers[2]):
                self.ask(s, "")
        self.assertEqual(self.rest(callers[1]), "\r\nYou were idle for too long. Goodbye.\r\n")
        for s in (callers[0], callers[2]):
            self.ask(s, "")
        self.assertTrue(bbs.wait("logged off$"), bbs.console)
        self.assertEqual(len(re.findall("logged off$", bbs.console, re.M)), 1, bbs.console)


class TestForum(Server):
    """The callers in the forums of a list, which a first run writes."""

    HEAD = "  No  Forum                           Messages   New\r\n"
    TWO = "\r\n2 Café Å> "
    ONE = "\r\n1 The wall> "

    def forums(self, names: str = "2|Caf\xe9 \xc5", settings: str = "") -> Bbs:
        """The server, with a list. A typed line is ASCII, so the names'
        other letters come as their codes."""
        text = "".join(c if 31 < ord(c) < 127 else f'" + CHR$({ord(c)}) + "' for c in names + "\n")
        return self.start(LOAD + settings + f'@START APPEND#1, FORUM$: PRINT#1, "{text}"; : DCLOSE#1\rRUN\r')

    def enter_forum(self, bbs: Bbs, name: str = "anna") -> socket.socket:
        """Logged in, in the first of several forums."""
        s = self.call(bbs)
        s.sendall(name.encode() + b"\r\n" + REGISTER)
        self.assertIn(f"Welcome, {name.upper()}. ", self.until(s, self.ONE))
        return s

    # Three messages in the wall, and in forum 2 three with the second deleted
    MESSAGES = ('@START FOR FM = 1 TO 2: APPEND#1, FNWALL$\r'
                '@START FOR K = 1 TO 3: PRINT#1, "@1|"; STR$(K); "|t|BO|1|3|s"; STR$(K): PRINT#1, " x": NEXT K\r'
                '@START IF FM = 2 THEN PRINT#1, "@1|2|t|BO|0|0|"\r'
                '@START DCLOSE#1: NEXT FM\r')

    def test_new_messages(self) -> None:
        """N over two forums, with a deleted one among the new, N *, a post of
        one's own, and the counts at the login, in F, and in F n."""
        bbs = self.forums("2|Two", "@SET NCH = 2\r" + self.MESSAGES)
        s = self.call(bbs)
        s.sendall(b"anna\r\n" + REGISTER)
        self.assertIn("Welcome, ANNA. There are 3 messages, 3 of them new. Type ? for help.\r\n"
                      "There are 2 new messages in other forums. F lists the forums.\r\n", self.until(s, self.ONE))
        two = "\r\n2 Two> "
        for k in (1, 2, 3):
            self.assertEqual(self.ask(s, "n", self.ONE), f"Message {k}, by BO, t\r\nSubject: s{k}\r\n\r\nx\r\n")
        self.assertEqual(self.ask(s, "N", two), "There are no new messages in The wall. On to 2 Two.\r\n\r\n"
                                                "Message 1, by BO, t\r\nSubject: s1\r\n\r\nx\r\n")
        self.assertIn("Subject: s3\r\n", self.ask(s, "n", two))
        self.assertEqual(self.ask(s, "n", two), "There are no new messages.\r\n")
        self.assertEqual(self.ask(s, "a", " 1: "), "Answer to message 3: Re: s3\r\n"
                         "Up to 20 lines. A line with only . ends the message, /A drops it.\r\n")
        self.ask(s, ".", two)           # nothing was new, so it is seen
        self.assertRegex(self.ask(s, "f", two), r"The wall +3 +0\r\n   2  Two +3 +0\r\n$")
        bo = self.call(bbs)
        bo.sendall(b"bo\r\n" + REGISTER)
        self.assertIn("There are 3 messages, 3 of them new. Type ? for help.\r\n"
                      "There are 3 new messages in other forums.", self.until(bo, self.ONE))
        self.ask(bo, "p", "Subject: ")
        self.ask(bo, "four", " 1: ")
        self.ask(bo, ".", self.ONE)     # new ones were there, so it is not seen
        self.assertRegex(self.ask(bo, "f", self.ONE), r"The wall +4 +4\r\n")
        self.assertRegex(self.ask(s, "f", two), r"The wall +4 +1\r\n   2  Two +3 +0\r\n$")
        self.assertEqual(self.ask(s, "f 1", self.ONE), "The wall: There are 4 messages, 1 of them new.\r\n")
        self.ask(s, "r 4", self.ONE)    # moves no mark
        self.assertEqual(self.ask(s, "n  *", self.ONE), "All messages in The wall are marked as seen.\r\n")
        self.assertEqual(self.ask(s, "f 1", self.ONE), "The wall: There are 4 messages.\r\n")
        self.assertEqual(self.ask(s, "n", self.ONE), "There are no new messages.\r\n")
        self.assertNotRegex(bbs.console, r" in \d+$")

    def test_pages(self) -> None:
        """Lists of 42, 20, 21, and 20 messages to their ends. An empty line goes
        on right after a list only, and deleted messages do not count."""
        bbs = self.forums('2|B" + CHR$(10) + "3|C" + CHR$(10) + "4|D', "@SET NCH = 2\r"
                          '@START FOR FM = 1 TO 4: APPEND#1, FNWALL$\r'
                          '@START FOR K = 1 TO VAL(MID$("45202121", 2 * FM - 1, 2))\r'
                          '@START A$ = "|t|BO|0|0|": PRINT#1, "@1|"; STR$(K); A$; "s"; STR$(K)\r'
                          '@START IF FM = 1 AND (K = 45 OR K = 30 OR K = 7) THEN PRINT#1, "@1|"; STR$(K); A$\r'
                          '@START IF FM = 4 AND K = 1 THEN PRINT#1, "@1|"; STR$(K); A$\r'
                          '@START NEXT K: DCLOSE#1: NEXT FM\r')
        s, other = self.enter_forum(bbs), self.enter_forum(bbs, "bo")
        one = self.ONE
        more = "RETURN lists older ones."

        def listed(line: str, prompt: str, *numbers: int, go_on: bool = False, s: socket.socket = s) -> None:
            rows = self.ask(s, line, prompt).split("\r\n")
            self.assertEqual(rows.pop(), "")
            if go_on:
                self.assertEqual(rows.pop(), more)
            self.assertEqual(rows.pop(0), "  No  Date              Author            Subject")
            self.assertEqual([(row.split()[0], row.split()[-1]) for row in rows],
                             [(str(n), f"s{n}") for n in numbers])

        first = [n for n in range(44, 23, -1) if n != 30]
        second = [n for n in range(23, 2, -1) if n != 7]
        self.assertEqual(self.ask(s, "", one), "")
        listed("l", one, *first, go_on=True)
        listed("", one, *second, go_on=True)
        listed("l", one, *first, go_on=True, s=other)   # has a place of its own
        listed("", one, 2, 1)
        self.assertEqual(self.ask(s, "", one), "")
        listed("", one, *second, go_on=True, s=other)
        for line in ("l 45", "l44", "L 999"):
            listed(line, one, *first, go_on=True)
        listed("l 30", one, *range(29, 9, -1), go_on=True)
        listed("", one, 9, 8, 6, 5, 4, 3, 2, 1)
        listed("l 1", one, 1)
        for line in ("w", "r 44", "x", "l x", "l 0"):     # after another command
            self.ask(s, "l", one)
            self.ask(s, line, one)
            self.assertEqual(self.ask(s, "", one), "", line)
        for line in ("l x", "l -1", "l 1 2"):
            self.assertEqual(self.ask(s, line, one), "L needs the number of a message, as in L 17.\r\n")
        self.assertEqual(self.ask(s, "l 0", one), "There are no messages from 0 down.\r\n")
        # The LF or NUL of RETURN is no empty line, also when it comes late
        for end in (b"\n", b"\0"):
            s.sendall(b"l\r")
            self.until(s, more + "\r\n" + one)
            s.sendall(end)
            s.settimeout(0.5)
            with self.assertRaises(TimeoutError):
                s.recv(1)
            s.settimeout(10)
        self.ask(s, "f 2", "\r\n2 B> ")     # the place is left with the forum
        self.assertEqual(self.ask(s, "", "\r\n2 B> "), "")
        listed("l", "\r\n2 B> ", *range(20, 0, -1))
        self.assertEqual(self.ask(s, "", "\r\n2 B> "), "")
        self.ask(s, "f 3", "\r\n3 C> ")
        listed("l", "\r\n3 C> ", *range(21, 1, -1), go_on=True)
        listed("", "\r\n3 C> ", 1)
        self.ask(s, "f 4", "\r\n4 D> ")
        listed("l", "\r\n4 D> ", *range(21, 1, -1))
        self.assertEqual(self.ask(s, "l 1", "\r\n4 D> "), "There are no messages from 1 down.\r\n")
        self.assertNotRegex(bbs.console, r" in \d+$")

    def test_forums(self) -> None:
        """F, the prompt, and the same numbers in two forums."""
        bbs = self.forums()
        s = self.enter_forum(bbs)
        self.assertEqual(self.ask(s, "f", self.ONE), self.HEAD + "   1  The wall                               0     0\r\n"
                                                                 "   2  Café Å                                 0     0\r\n")
        self.ask(s, "p", "Subject: ")
        self.ask(s, "in one", " 1: ")
        self.assertEqual(self.ask(s, ".", self.ONE), "Message 1 is posted.\r\n")
        self.assertEqual(self.ask(s, "f 2", self.TWO), "Café Å: There are 0 messages.\r\n")
        self.assertEqual(self.ask(s, "r 1", self.TWO), "There is no message 1.\r\n")
        self.ask(s, "p", "Subject: ")
        self.ask(s, "in two", " 1: ")
        self.assertEqual(self.ask(s, ".", self.TWO), "Message 1 is posted.\r\n")
        self.assertIn("Subject: in two\r\n", self.ask(s, "r 1", self.TWO))
        self.assertIn("  in two\r\n", self.ask(s, "l", self.TWO))
        self.assertEqual(self.ask(s, "F1", self.ONE), "The wall: There is 1 message.\r\n")
        self.assertIn("Subject: in one\r\n", self.ask(s, "r 1", self.ONE))
        self.assertRegex(self.ask(s, "f", self.ONE), r"The wall +1 +0\r\n   2  Café Å +1 +0\r\n$")
        for text in ("posted message 1/1$", "posted message 2/1$", "read message 2/1$", "read message 1/1$"):
            self.assertTrue(bbs.wait(text), bbs.console)
        for bad in ("f 0", "f 3", "f 8", "f 9", "f 999"):
            self.assertEqual(self.ask(s, bad, self.ONE), f"There is no forum {bad[2:]}.\r\n")
        for bad in ("f x", "f -1", "forums"):
            self.assertEqual(self.ask(s, bad, self.ONE), "F needs the number of a forum, as in F 1.\r\n")
        self.assertNotRegex(bbs.console, r" in \d+$")

    def test_one_forum(self) -> None:
        """The wall alone has no name in the prompt."""
        bbs = self.start()
        s = self.login(bbs)
        self.assertEqual(self.ask(s, "f"), self.HEAD + "   1  The wall                               0     0\r\n")
        self.assertEqual(self.ask(s, "f 1"), "The wall: There are 0 messages.\r\n")
        self.assertEqual(self.ask(s, "f 2"), "There is no forum 2.\r\n")

    def test_first_forum(self) -> None:
        """Without forum 1 a caller starts in the next one."""
        bbs = self.forums("1|\n3|Three\n5|Five")
        s = self.call(bbs)
        s.sendall(b"anna\r\n" + REGISTER)
        self.assertIn("There are 0 messages.", self.until(s, "\r\n3 Three> "))
        self.assertEqual(self.ask(s, "f", "\r\n3 Three> "),
                         self.HEAD + "   3  Three                                  0     0\r\n"
                                     "   5  Five                                   0     0\r\n")

    def test_posts_at_once(self) -> None:
        """Two callers write in two forums, line by line, and then in one."""
        bbs = self.forums()
        a, b = self.enter_forum(bbs), self.enter_forum(bbs, "bo")
        for forum, prompt in ((2, self.TWO), (1, self.ONE)):
            self.ask(b, f"f {forum}", prompt)
            for s in (a, b):
                self.ask(s, "p", "Subject: ")
            for s, name in ((a, "anna"), (b, "bo")):
                self.ask(s, f"{name} {forum}", " 1: ")
            for k in range(2, 6):
                for s, name in ((a, "anna"), (b, "bo")):
                    self.ask(s, f"{name} line {k}", f"{k:2}: ")
            self.assertIn("posted", self.ask(b, ".", prompt))
            self.assertIn("posted", self.ask(a, ".", self.ONE))
        for s, prompt, n, name in ((a, self.ONE, 1, "anna 2"), (a, self.ONE, 2, "bo 1"), (a, self.ONE, 3, "anna 1"),
                                   (b, self.TWO, 1, "bo 2")):
            if prompt == self.TWO:
                self.ask(s, "f 2", prompt)
            text = self.ask(s, f"r {n}", prompt)
            self.assertIn(f"Subject: {name}\r\n", text)
            self.assertEqual(re.findall(r"^\w+ line \d", text, re.M),
                             [f"{name[:-2]} line {k}" for k in range(2, 6)])

    def test_forum_fails(self) -> None:
        """The other forums work on, and the failed one is read again."""
        bbs = self.forums(settings='@SET DN$ = ""\r@SCAN F$ = DIR$(DN$, FNWALL$)\r'
                                   '@COMMAND IF C$ = "AWAY" THEN DN$ = "NONE": P$ = FPRE$: FPRE$ = "NONE/": ENDPROC\r'
                                   '@COMMAND IF C$ = "BACK" THEN DN$ = "": FPRE$ = P$: ENDPROC\r')
        s = self.enter_forum(bbs)
        self.ask(s, "f 2", self.TWO)
        self.ask(s, "p", "Subject: ")
        self.ask(s, "in two", " 1: ")
        self.ask(s, ".", self.TWO)
        self.ask(s, "away", self.TWO)
        self.assertEqual(self.ask(s, "r 1", self.TWO), "The messages cannot be read now.\r\n")
        self.assertRegex(self.ask(s, "f", self.TWO), r"The wall +0 +0\r\n   2  Café Å +\? +\?\r\n$")
        self.assertEqual(self.ask(s, "f 1", self.ONE), "The wall: There are 0 messages.\r\n")
        self.assertEqual(self.ask(s, "f 2", self.TWO), "The messages cannot be read now.\r\n")
        self.ask(s, "back", self.TWO)
        self.assertEqual(self.ask(s, "f 2", self.TWO), "Café Å: There is 1 message.\r\n")


class TestLogin(Server):
    """The registration and the login."""

    ASK = "There is no user {}. Register this name (Y/N)? "
    CHOOSE = ("Choose a password of 8 to 64 characters. It is sent in the clear, so use one\r\n"
              "that you have nowhere else. /A drops the registration.\r\n")
    WRONG = "\r\nThat is not the password.\r\n"
    NAME = "Your name: "
    FILE = "USERS.TXT"

    def users(self) -> str:
        return subprocess.run(["mtype", "-i", self.card, "::NICE/BBS/USERS.TXT"],
                              check=True, capture_output=True).stdout.decode("latin-1")

    def quick(self, settings: str = "") -> Bbs:
        """With no wait after a wrong password."""
        return self.start(LOAD + "@SET PWAIT = 0\r" + settings + "RUN\r")

    def test_bytes(self) -> None:
        """The draft of PLAN.md, with the options that hide the passwords."""
        bbs = self.quick()
        s = self.call(bbs)
        hide, show = b"\xff\xfb\x01", b"\xff\xfc\x01\r\n"
        for line, answer in (
                ("anna", self.ASK.format("ANNA").encode()),
                ("y", self.CHOOSE.encode() + hide + b"Password: "),
                ("PassWord æøå", show + hide + b"Again: "),
                ("PassWord æøå", show + b"Welcome, ANNA. There are 0 messages. Type ? for help.\r\n\r\n> ")):
            s.sendall(line.encode() + b"\r\n")
            self.assertEqual(get(s, len(answer)), answer)
        s.sendall(b"q\r\n")
        self.rest(s)
        s = self.call(bbs)
        s.sendall(b"Anna\r\npassword \xc3\xa6\xc3\xb8\xc3\xa5\r\n")
        answer = hide + b"Password: " + show + b"That is not the password.\r\n" + hide + b"Password: "
        self.assertEqual(get(s, len(answer)), answer)
        self.assertEqual(self.ask(s, "PassWord æøå"),
                         "\r\nWelcome, ANNA. There are 0 messages. Type ? for help.\r\n"
                         "There was 1 wrong password since your last call.\r\n")

    def test_echo(self) -> None:
        """With the BBS's echo, a password is not shown, and no option hides it."""
        bbs = self.quick()
        s = self.call(bbs)
        s.sendall(b"\xff\xfd\x01\xff\xfd\x03")
        for line, answer in (
                ("anna", "anna\r\n" + self.ASK.format("ANNA")),
                ("y", "y\r\n" + self.CHOOSE + "Password: "),
                ("PassWord æøå", "\r\nAgain: "),
                ("PassWord æøå", "\r\nWelcome, ANNA. There are 0 messages. Type ? for help.\r\n\r\n> "),
                ("w", "w\r\n")):
            s.sendall(line.encode() + b"\r\n")
            self.assertEqual(get(s, len(answer.encode())), answer.encode())

    def test_record(self) -> None:
        """What the card has is the hash, and it is enough after a restart."""
        bbs = self.start(LOAD + "@SET ITER = 7\r@COMMAND IF C$ = \"STOP\" THEN DONE = 1\rRUN\r")
        for name in ("anna", "bo"):     # with the same password
            s = self.login(bbs, name)
        s.sendall(b"stop\r\n")
        self.assertTrue(bbs.wait("^The server is stopped$"), bbs.console)
        self.assertNotIn(PASSWORD, bbs.console)
        records = [line.split("|") for line in self.users().splitlines()]
        self.assertEqual([record[:2] + record[3:5] for record in records],
                         [["@1", "ANNA", "U", "7"], ["@1", "BO", "U", "7"]])
        for record in records:
            self.assertRegex(record[2], TestSession.DATE)
            self.assertEqual(record[6], hashlib.pbkdf2_hmac("sha256", PASSWORD.encode(), bytes.fromhex(record[5]),
                                                            7).hex().upper())
        self.assertNotEqual(records[0][5], records[1][5])

    def test_again(self) -> None:
        """A user of the file of another run, with that record's iterations."""
        bbs = self.start()
        self.login(bbs).close()
        self.assertTrue(bbs.wait("hung up$"), bbs.console)
        s = self.call(bbs)
        self.assertEqual(self.ask(s, "ANNA", "Password: "), "")
        self.assertIn("Welcome, ANNA. ", self.ask(s, PASSWORD))

    def test_register(self) -> None:
        """What is no password, and the ways out."""
        bbs = self.start()
        s = self.call(bbs)
        again = self.ASK.format("ANNA")
        for line in ("n", "", " N "):
            self.ask(s, "anna", again)
            self.assertEqual(self.ask(s, line, self.NAME), "")
        self.ask(s, "anna", again)
        self.assertEqual(self.ask(s, "what", again), "")
        self.assertEqual(self.ask(s, "Y", "Password: "), self.CHOOSE)
        for bad in ("", "1234567", "x" * 65, "x" * 1000):
            self.assertEqual(self.ask(s, bad, "Password: "), "\r\nA password has 8 to 64 characters.\r\n")
        self.assertEqual(self.ask(s, PASSWORD, "Again: "), "\r\n")
        self.assertEqual(self.ask(s, PASSWORD.upper(), "Password: "), "\r\nThe two are not the same.\r\n")
        self.assertEqual(self.ask(s, "/a", self.NAME), "\r\n")
        self.ask(s, "anna", again)
        self.ask(s, "y", "Password: ")
        self.ask(s, PASSWORD, "Again: ")
        self.assertEqual(self.ask(s, "/A", self.NAME), "\r\n")
        self.assertNotIn("registered", bbs.console)
        for name, password in (("anna", "12345678"), ("bo", "x" * 64), ("carl", " a | b  ")):
            self.assertIn(f"Welcome, {name.upper()}. ", self.enter(s, name, password))
            s.sendall(b"q\r\n")
            self.rest(s)
            s = self.call(bbs)
            self.assertIn(f"Welcome, {name.upper()}. ", self.enter(s, name, password))
            s.sendall(b"q\r\n")
            self.rest(s)
            s = self.call(bbs)

    def test_wrong(self) -> None:
        """Three wrong passwords, with a wait after each, and their count."""
        bbs = self.start(LOAD + "@SET PWAIT = 1E6\rRUN\r")
        self.login(bbs)
        s = self.call(bbs)
        self.ask(s, "anna", "Password: ")
        for wrong in ("wrong", "x" * 70):
            start = time.monotonic()
            self.assertEqual(self.ask(s, wrong, "Password: "), self.WRONG)
            self.assertGreater(time.monotonic() - start, 0.9)
        s.sendall(b"secret passwore\r\n")
        self.assertEqual(self.rest(s), "\r\nThat is not the password. Goodbye.\r\n")
        self.assertTrue(bbs.wait("wrong password for ANNA$", count=3), bbs.console)
        s = self.call(bbs)
        self.ask(s, "anna", "Password: ")
        self.assertEqual(self.ask(s, "", self.NAME), "\r\n")  # back to the name, and no try
        self.assertTrue(self.enter(s, "anna").endswith("There were 3 wrong passwords since your last call.\r\n"))
        self.assertNotIn("wrong", self.enter(self.call(bbs), "anna"))

    def test_twice(self) -> None:
        """A second login ends the first, also in the middle of a post."""
        bbs = self.start()
        told = "\r\nYou logged in from elsewhere, so this call ends. Goodbye.\r\n"
        first = self.login(bbs)
        bo = self.login(bbs, "bo")
        self.ask(first, "p", "Subject: ")
        self.ask(first, "half", " 1: ")
        second = self.login(bbs)
        self.assertEqual(self.rest(first), told)
        self.assertEqual(self.ask(second, "w").count("\r\n"), 3)
        self.assertEqual(self.ask(bo, "l"), "There are no messages yet. P posts one.\r\n")

    def test_same_name_at_once(self) -> None:
        """Two who register it: the second is told that it is taken."""
        bbs = self.start()
        a, b = self.call(bbs), self.call(bbs)
        for s in (a, b):
            self.ask(s, "anna", "(Y/N)? ")
            self.ask(s, "y", "Password: ")
            self.ask(s, PASSWORD, "Again: ")
        self.assertIn("Welcome", self.ask(a, PASSWORD))
        self.assertEqual(self.ask(b, PASSWORD, self.NAME), "\r\nThe name ANNA was taken meanwhile.\r\n")

    def test_others_meanwhile(self) -> None:
        """A caller is served while a hash is made, and one who is lost in
        the middle of one registers nothing."""
        bbs = self.start(LOAD + "@SET ITER = 1\r@COMMAND IF C$ = \"SLOW\" THEN ITER = 1500: ENDPROC\rRUN\r")
        s = self.login(bbs)
        self.ask(s, "slow")
        start = time.monotonic()
        other = self.call(bbs)
        other.sendall(b"bo\r\n" + REGISTER)
        rounds = 0
        while not re.search("registered BO$", bbs.console, re.M):
            asked = time.monotonic()
            self.ask(s, "?")
            self.assertLess(time.monotonic() - asked, 0.5)
            rounds += 1
            bbs.wait("registered BO$", 0)
        self.assertGreater(time.monotonic() - start, 1)
        self.assertGreater(rounds, 5)
        lost = self.call(bbs)
        lost.sendall(b"carl\r\n" + REGISTER)
        time.sleep(0.5)
        lost.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
        lost.close()
        self.assertTrue(bbs.wait("lost, reset by the caller$"), bbs.console)
        time.sleep(1)
        self.ask(s, "?")
        self.assertNotIn("registered CARL", bbs.console)
        self.assertNotRegex(bbs.console, r" in \d+$")

    def test_change(self) -> None:
        """Only the new password works then, also after another start's read
        of the file, and what is no new one changes nothing."""
        bbs = self.quick("@COMMAND IF C$ = \"READ\" THEN UOK = 0: ENDPROC\r")
        s = self.login(bbs)
        keeps = self.CHOOSE.replace("drops the registration", "keeps the old one")
        stays = "\r\nThe password stays as it was.\r\n"
        self.assertEqual(self.ask(s, "c", "Old password: "), "")
        self.assertEqual(self.ask(s, ""), stays)
        self.ask(s, "c", "Old password: ")
        self.assertEqual(self.ask(s, "wrong one", "Old password: "), self.WRONG)
        self.assertEqual(self.ask(s, PASSWORD, "New password: "), "\r\n" + keeps)
        self.assertEqual(self.ask(s, "short", "New password: "), "\r\nA password has 8 to 64 characters.\r\n")
        self.ask(s, "the new one", "Again: ")
        self.assertEqual(self.ask(s, "the new ONE", "New password: "), "\r\nThe two are not the same.\r\n")
        self.assertEqual(self.ask(s, "/a"), stays)
        self.ask(s, "c", "Old password: ")
        self.ask(s, PASSWORD, "New password: ")
        self.ask(s, "the new one", "Again: ")
        other = self.login(bbs, "bo")
        self.assertRegex(self.ask(other, "w"), r"ANNA .* menu\r\nBO .* menu\r\n$")
        self.assertEqual(self.ask(s, "the new one"), "\r\nThe password is changed.\r\n")
        self.assertTrue(bbs.wait("changed the password$"), bbs.console)
        self.assertEqual(self.ask(s, "l"), "There are no messages yet. P posts one.\r\n")
        for _ in range(2):
            again = self.call(bbs)
            self.ask(again, "anna", "Password: ")
            self.assertEqual(self.ask(again, PASSWORD, "Password: "), self.WRONG)
            self.assertIn("Welcome, ANNA. ", self.ask(again, "the new one"))
            self.ask(again, "read")
            again.sendall(b"q\r\n")
            self.rest(again)
            again.close()
        self.assertNotRegex(bbs.console, r" in \d+$|the new one")

    def test_change_fails(self) -> None:
        """Three wrong old passwords end the call, and without the file
        nothing is changed."""
        bbs = self.quick('@COMMAND IF C$ = "AWAY" THEN USER$ = "NONE/X": UOK = 0: ENDPROC\r'
                         '@COMMAND IF C$ = "BACK" THEN USER$ = "' + self.FILE + '": ENDPROC\r')
        s = self.login(bbs)
        self.ask(s, "c", "Old password: ")
        for _ in range(2):
            self.ask(s, "wrong one", "Old password: ")
        s.sendall(b"wrong one\r\n")
        self.assertEqual(self.rest(s), "\r\nThat is not the password. Goodbye.\r\n")
        s = self.login(bbs)
        other = self.login(bbs, "bo")
        self.ask(s, "c", "Old password: ")
        self.ask(s, PASSWORD, "New password: ")
        self.ask(s, "the new one", "Again: ")
        self.ask(other, "away")
        self.assertEqual(self.ask(s, "the new one"), "\r\nThe password cannot be changed now.\r\n"
                                                     "The password stays as it was.\r\n")
        self.ask(other, "back")
        self.login(bbs)

    def test_full(self) -> None:
        """There is no room for one more, and those who are there get in."""
        bbs = self.start(LOAD + "@SET UMAX = 1\rRUN\r")
        self.login(bbs)
        s = self.call(bbs)
        self.assertEqual(self.ask(s, "bo", self.NAME), "There is no user BO, and no room for a new one.\r\n")
        self.assertIn("Welcome", self.enter(s, "anna"))

    def test_no_users(self) -> None:
        """No one gets in, or can take a name, while the file cannot be read."""
        bbs = self.start(LOAD + '@COMMAND IF C$ = "AWAY" THEN USER$ = "NONE/X": UOK = 0: ENDPROC\rRUN\r')
        s = self.login(bbs)
        self.ask(s, "away")
        other = self.call(bbs)
        for name in ("anna", "bo"):
            self.assertEqual(self.ask(other, name, self.NAME),
                             "The users cannot be read now, so no one can log in.\r\n")

    def test_telnet(self) -> None:
        """GNU telnet itself, in a terminal: its screen has no password."""
        telnet = shutil.which("telnet")
        if telnet is None:
            self.skipTest("no telnet")
        bbs = self.start()
        fd, tty = pty.openpty()
        self.addCleanup(os.close, fd)
        client = subprocess.Popen([telnet, bbs.host, str(bbs.port)], stdin=tty, stdout=tty, stderr=tty,
                                  start_new_session=True)
        self.addCleanup(client.wait)
        self.addCleanup(client.kill)
        os.close(tty)
        screen = b""

        def until(text: bytes, since: int = -1) -> None:
            """The screen ends with text, or has it after byte since."""
            nonlocal screen
            end = time.monotonic() + 10
            while not (text in screen[since:] if since >= 0 else screen.endswith(text)):
                self.assertLess(time.monotonic(), end, screen)
                if select.select([fd], [], [], 0.1)[0]:
                    screen += os.read(fd, 4096)

        for prompt, line in ((b"Your name: ", b"anna"), (b"(Y/N)? ", b"y"), (b"Password: ", b"secrex\x7ft words"),
                             (b"Again: ", b"secret words"), (b"\r\n\r\n> ", b"w"), (b"\r\n\r\n> ", b"q")):
            until(prompt)
            time.sleep(0.2)             # telnet has answered the options
            mark = len(screen)
            os.write(fd, line + b"\r")
            if not prompt.endswith((b"Password: ", b"Again: ")):
                # The BBS's echo, with its answer right after it
                until(line + b"\r\n", mark)
        self.assertIn(b"Register this name (Y/N)? y\r\n", screen)
        self.assertNotIn(b"secre", screen)
        self.assertNotIn(b"words", screen)
        self.assertNotIn("secre", bbs.console)


class TestPorts(Server):
    """Two ports, both of telnet, on the board's four channels."""

    TWO = LOAD + "@SET SPORT = 2222\r"
    # The state and the port of each channel, 1 for SPORT, in a line when one changes
    WATCH = ('@SET WA$ = ""\r@ROUND A$ = "": FOR N = 1 TO NF: A$ += " " + STR$(TCPSTATE(N)) + "/" + STR$(LI(N)): NEXT N\r'
             '@ROUND IF A$ <> WA$ THEN WA$ = A$: PRINT "now"; A$\r')

    def dial(self, bbs: Bbs, second: bool, answer: bytes = BANNER) -> socket.socket:
        """A caller of PORT, or of the second port, who gets the answer. A port has
        no listener for a round of the loop or two after another caller came."""
        end = time.monotonic() + 10
        while True:
            s = socket.create_connection((bbs.host, bbs.ssh_port if second else bbs.port), timeout=10)
            self.addCleanup(s.close)
            try:
                got = get(s, len(answer))
            except ConnectionResetError:
                got = b""
            if got or time.monotonic() > end:
                self.assertEqual(got, answer, bbs.console)
                return s
            s.close()
            time.sleep(0.02)

    def no_answer(self, bbs: Bbs, busy: bool) -> None:
        """Nothing listens on PORT. NiceMon passes over a caller while others of
        the port are on, busy, and the caller's TCP tries again. With no others it
        resets the caller."""
        with socket.create_connection((bbs.host, bbs.port), timeout=1) as s:
            with self.assertRaises(TimeoutError if busy else ConnectionResetError):
                s.recv(1)
            # A reset, so that the bridge does not go on trying
            s.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))

    def listens(self, bbs: Bbs, *channels: str) -> None:
        """Waits for the channels to be as told, 5/1 for one that listens on SPORT."""
        end = time.monotonic() + 10
        while (now := re.findall(r"^now (.*)$", bbs.console, re.M)[-1:]) != [" ".join(channels)]:
            self.assertLess(time.monotonic(), end, (channels, now, bbs.console))
            time.sleep(0.02)

    def test_ports(self) -> None:
        """Every order of three callers of the two ports. The fourth is told on
        SPORT that the board is full, and on PORT nobody answers. When one has left,
        both ports have room again."""
        for order in part(tuple(range(8))):
            with self.subTest(order=order):
                bbs = self.start(self.TWO + "RUN\r", "^Port 2323, 2222, Q stops")
                callers = []
                for k, name in enumerate(("anna", "bo", "carl")):
                    s = self.dial(bbs, bool(order >> k & 1))
                    self.assertIn(f"Welcome, {name.upper()}. ", self.enter(s, name))
                    callers.append(s)
                for _ in range(2):
                    s = self.dial(bbs, True, FULL % b"3 callers")
                    self.assertEqual(self.rest(s), "")
                    s.close()
                    time.sleep(0.2)     # until the channel listens again
                self.no_answer(bbs, order < 7)
                self.assertIn("turned away, the board is full", bbs.console)
                self.ask(callers[1], "q", "Goodbye, BO.\r\n")
                callers[1].close()
                for second in (False, True):
                    s = self.dial(bbs, second)
                    s.close()
                    self.assertTrue(bbs.wait("hung up$", count=1 + second), bbs.console)
                for s in (callers[0], callers[2]):
                    self.assertEqual(self.ask(s, "r 1"), "There is no message 1.\r\n")
                self.assertNotRegex(bbs.console, r" in \d+$")
                bbs.close()

    def test_who_listens(self) -> None:
        """The ports of the free channels, as callers come and go."""
        bbs = self.start(self.TWO + self.WATCH + "RUN\r", "^Port ")
        self.listens(bbs, "5/1", "5/0", "5/1", "0/0")
        a = self.dial(bbs, False)       # on channel 2, so channel 4 has its port
        self.listens(bbs, "5/1", "2/0", "5/1", "5/0")
        b = self.dial(bbs, False)       # on 4, and channel 3 changes ports
        self.listens(bbs, "5/1", "2/0", "5/0", "2/0")
        c = self.dial(bbs, True)        # on 1, and the last one is SPORT's
        self.listens(bbs, "2/1", "2/0", "5/1", "2/0")
        b.close()                       # 4 gets PORT, which has no other
        self.listens(bbs, "2/1", "2/0", "5/1", "5/0")
        a.close()                       # 2 gets SPORT, as each port has one
        self.listens(bbs, "2/1", "5/1", "5/1", "5/0")
        c.close()                       # 1 gets PORT, and 4 is not needed
        self.listens(bbs, "5/0", "5/1", "5/1", "0/0")

    def test_second_port_alone(self) -> None:
        bbs = self.start(LOAD + "@SET PORT = 0: SPORT = 2222\rRUN\r", "^Port 2222, ")
        self.dial(bbs, True)
        self.no_answer(bbs, False)

    def test_no_port(self) -> None:
        bbs = self.boot(LOAD + "@SET PORT = 0\rRUN\r")
        self.assertTrue(bbs.wait("^The BBS needs a PORT or an SPORT$", START), bbs.console)

    def test_one_caller(self) -> None:
        """With NCH = 1 there are two channels, one for each port."""
        bbs = self.start(self.TWO + ONE + "RUN\r", "^Port ")
        for second in (False, True, False):
            s = self.dial(bbs, second)
            self.dial(bbs, True, FULL % b"1 caller").close()
            self.no_answer(bbs, not second)
            s.close()
            time.sleep(0.3)


class TestQueue(Server):
    """The queue of the output, with a caller who takes none for a while."""

    BODY = [f"{k:2} ".ljust(78, "x") for k in range(1, 20)]
    PAGE = "Subject: long\r\n\r\n" + "".join(line + "\r\n" for line in BODY)

    def posted(self, settings: str = "") -> Bbs:
        """With a long message 1 of ANNA, who has left again."""
        bbs = self.start(LOAD + settings + "RUN\r")
        s = self.login(bbs)
        self.post(s, "long", *self.BODY)
        s.sendall(b"q\r\n")
        self.rest(s)
        s.close()
        self.assertTrue(bbs.wait("quit$"), bbs.console)
        time.sleep(0.5)                 # until the channel listens again
        return bbs

    def stuck(self, bbs: Bbs, lines: bytes) -> "tuple[Stuck, Conn]":
        script = Stuck(lines, b"Subject: long")
        c = bbs.connect(script)
        self.assertTrue(bbs.wait("read message 1$"), bbs.console)
        time.sleep(0.5)                 # the ring and the window are full
        self.assertEqual(c.window, 0)
        return script, c

    def got(self, c: Conn, pattern: str) -> str:
        """What the caller has, once it matches."""
        end = time.monotonic() + 10
        while not re.search(pattern, c.received.decode("latin-1")):
            self.assertLess(time.monotonic(), end, c.received)
            time.sleep(0.02)
        return c.received.decode("latin-1")

    def test_stuck(self) -> None:
        """The others are served meanwhile, and later the page is whole."""
        bbs = self.posted()
        script, c = self.stuck(bbs, b"bo\r\n" + REGISTER + b"r 1\r\nr 99\r\n")
        s = self.login(bbs, "carl")
        start = time.monotonic()
        for _ in range(5):
            self.assertIn(self.PAGE, self.ask(s, "r 1"))
        self.assertLess(time.monotonic() - start, 5)
        self.assertNotIn(self.BODY[-1], c.received.decode("latin-1"))
        script.open(bbs, c)
        self.assertIn(self.PAGE + "\r\n> There is no message 99.\r\n", self.got(c, "99\\.\r\n\r\n> $"))

    def test_stuck_for_good(self) -> None:
        """The idle limit ends it, and the next caller gets none of its queue."""
        bbs = self.posted(ONE + "@SET TCLOSE = 1E6\r@SET IDLE = 0.04\r")
        _, c = self.stuck(bbs, b"bo\r\n" + REGISTER + b"r 1\r\n")
        self.assertTrue(bbs.wait("logged off$"), bbs.console)
        self.assertTrue(bbs.wait("gone, reset$"), bbs.console)
        self.assertNotIn("Goodbye", c.received.decode("latin-1"))
        s = self.login(bbs)
        self.assertEqual(self.ask(s, "r 99"), "There is no message 99.\r\n")

    def test_last_words(self) -> None:
        """They come after the page, when the caller takes it in time."""
        bbs = self.posted("@SET TCLOSE = 1E7\r")
        script, c = self.stuck(bbs, b"bo\r\n" + REGISTER + b"r 1\r\nq\r\n")
        script.open(bbs, c)
        text = self.got(c, "Goodbye, BO\\.\r\n$")
        self.assertIn(self.PAGE + "\r\n> Goodbye", text)
        end = time.monotonic() + 3
        while not c.got_fin and time.monotonic() < end:
            time.sleep(0.02)
        self.assertTrue(c.got_fin)

    def test_lost(self) -> None:
        """A reset in the middle of a page, and what the caller sent last."""
        bbs = self.posted(ONE)
        _, c = self.stuck(bbs, b"bo\r\n" + REGISTER + b"r 1\r\np\r\nlast\r\ntext\r\n.\r\n")
        with bbs.peer.lock:
            c.rst()
        self.assertTrue(bbs.wait("posted message 2$"), bbs.console)
        self.assertTrue(bbs.wait("lost, reset by the caller$"), bbs.console)
        self.assertEqual(self.ask(self.login(bbs), "r 99"), "There is no message 99.\r\n")


class TestSysop(Server):
    """The sysop's screen and keys, during a run, with one channel unless
    the settings have another NCH."""

    kind = LinkedBbs
    FILE = "BBS.LOG"
    MESSAGES, LOG = 8, 18               # the rows of the titles
    KEYS = " D Delete  R Read  T Throw out  N/P Page  F Forums  U Users  L Log  Q Quit"
    USER_KEYS = " K Lock/unlock  C Password  T Throw out  N/P Page  U Messages  L Log  Q Quit"
    FORUM_KEYS = " S Show  E Name  T Throw out  F Messages  U Users  L Log  Q Quit"
    SECOND = "F02.MSG"
    LINE = r"^ \d\d:\d\d:\d\d  {}  {:15}  {}$"

    def open(self, settings: str = "") -> LinkedBbs:
        bbs = cast(LinkedBbs, self.boot(LOAD_SCREEN + ONE + settings + "RUN\r"))
        self.assertTrue(bbs.wait("^NICE BBS", START), bbs.console)  # a look at the screen slows the LOAD
        self.shows(bbs, "^" + self.KEYS, 30)
        return bbs

    def shows(self, bbs: LinkedBbs, pattern: str, row: int = -1) -> List[str]:
        """Waits until the screen, or its row, has the pattern, and returns the screen."""
        end = time.monotonic() + 10
        while True:
            rows = bbs.screen()
            text = "\n".join(rows) if row < 0 else rows[row]
            if re.search(pattern, text, re.M):
                return rows
            self.assertLess(time.monotonic(), end, f"no {pattern} in\n" + "\n".join(rows))
            time.sleep(0.1)

    def test_color(self) -> None:
        """The setting's color, and white again after the end."""
        def colors() -> Set[int]:
            bbs.link.control(PAUSE)
            words = bbs.link.read(SCREEN, 32 * 80)
            bbs.link.control(0)
            return {w >> 8 for w in words}

        bbs = self.open()
        self.assertEqual(colors(), {0xCC8})
        bbs.type("q")
        self.shows(bbs, "^The server is stopped")
        self.assertEqual(colors(), {0xFFF})

    def event(self, bbs: LinkedBbs, channel: str, who: str, text: str) -> List[str]:
        return self.shows(bbs, self.LINE.format(channel, who, text))

    def asks(self, bbs: LinkedBbs, keys: str, answer: str) -> None:
        """What the bottom row is after the keys."""
        bbs.type(keys)
        self.shows(bbs, "^" + re.escape(" " * (answer != "") + answer) + "$", 31)

    def no_errors(self, bbs: LinkedBbs) -> None:
        self.assertNotRegex("\n".join(bbs.screen()), r" in \d+$")

    def stop(self, bbs: LinkedBbs) -> None:
        bbs.type("q")
        self.assertTrue(bbs.wait(r"^The server is stopped\nREADY\.$"), bbs.console)

    def log_file(self) -> str:
        return subprocess.run(["mtype", "-i", self.card, "::NICE/BBS/BBS.LOG"],
                              check=True, capture_output=True).stdout.decode("latin-1")

    def test_screen(self) -> None:
        bbs = self.open()
        rows = self.shows(bbs, r"^ NICE BBS V0\.7 +\d+\.\d+\.\d+\.\d+ port 2323 +\d{4}-\d\d-\d\d \d\d:\d\d:\d\d$", 0)
        self.assertEqual(len(rows[0]), 79)
        # The messages are drawn after the clock and the sessions
        rows = self.shows(bbs, "^" + " MESSAGES".ljust(57) + "0, deleted 0$", self.MESSAGES)
        self.assertEqual(rows[2], " SESSIONS".ljust(57) + "on 0 of 1, today 0")
        self.assertEqual(rows[5:7], [" 1  free", " 2  free"])
        self.assertEqual(rows[self.LOG], " LOG")
        s = self.call(bbs)
        self.shows(bbs, rf"^ 1  name {{24}}{re.escape(bbs.caller.ljust(17))}\d\d:\d\d:\d\d  0:0\d$", 5)
        self.enter(s, "søren")
        self.event(bbs, "1", bbs.caller, "logged in as SØREN")
        for k in range(1, 9):
            self.post(s, f"{k} blåbærgrød " + "x" * 70, "one", "two")
        self.ask(s, "r 2")
        rows = self.shows(bbs, r"^ 1  menu       SØREN +\S+ +\S+  \d:\d\d   R 2$", 5)
        self.assertEqual(rows[2], " SESSIONS".ljust(57) + "on 1 of 1, today 1")
        self.assertEqual(rows[self.MESSAGES], " MESSAGES".ljust(57) + "8, deleted 0")
        for k, row in enumerate(rows[self.MESSAGES + 3:self.LOG - 1]):
            self.assertRegex(row, rf"^    {8 - k}  {TestSession.DATE} SØREN                2  {8 - k} blåbærgrød x{{18}}$")
        self.event(bbs, "1", bbs.caller, "read message 2")
        self.ask(s, "p", "Subject: ")
        self.shows(bbs, "^ 1  writing ", 5)
        self.assertNotEqual(bbs.screen()[0], self.shows(bbs, " 0:0[2-9]   P$", 5)[0])
        s.close()
        self.shows(bbs, "^ 1  free$", 5)
        self.event(bbs, "1", bbs.caller, "hung up")
        bbs.type("n")
        self.shows(bbs, "^    2  ", self.MESSAGES + 3)
        bbs.type("n")                   # there are no older ones
        rows = self.shows(bbs, "^    1  ", self.MESSAGES + 4)
        self.assertEqual(rows[self.MESSAGES + 5], "")
        bbs.type("p")
        self.shows(bbs, "^    8  ", self.MESSAGES + 3)
        self.no_errors(bbs)

    def test_log(self) -> None:
        """It scrolls, and L gives it more rows."""
        bbs = self.open()
        s = self.login(bbs)
        self.post(s, "one")
        for _ in range(14):
            self.ask(s, "r 1")
        rows = self.event(bbs, "1", bbs.caller, "read message 1")
        self.assertNotIn("", rows[self.LOG + 2:29])
        bbs.type("l")
        self.shows(bbs, "^ LOG$", self.MESSAGES)
        self.shows(bbs, self.LINE.format("-", "board", "started, V0.7"), self.MESSAGES + 2)
        time.sleep(0.5)                 # the rows below are drawn after it
        rows = bbs.screen()
        self.assertEqual(len([row for row in rows if "read message" in row]), 14)
        bbs.type("l")
        self.shows(bbs, "^ MESSAGES", self.MESSAGES)
        self.no_errors(bbs)

    def test_error(self) -> None:
        """An error is a line of the log, and the screen does not scroll."""
        bbs = self.open('@COMMAND IF C$ = "X" THEN DOPEN#1, "NONE/X": ENDPROC\r')
        s = self.login(bbs)
        for _ in range(20):
            self.ask(s, "x")
        rows = self.shows(bbs, r"  -  board            File error \d+.* in \d+$")
        self.assertTrue(rows[0].startswith(" NICE BBS"))
        self.assertEqual(rows[30], self.KEYS)

    def test_read(self) -> None:
        """A message of 19 lines, up to the next key, while a caller is served."""
        bbs = self.open()
        s = self.login(bbs)
        self.ask(s, "p", "Subject: ")
        self.ask(s, "long", " 1: ")
        for k in range(1, 19):
            self.ask(s, f"{k} ".ljust(78, "ø"), f"{k + 1:2}: ")
        self.ask(s, "last", "20: ")
        self.ask(s, ".")
        self.asks(bbs, "r", "Read message: _")
        self.asks(bbs, "1", "Read message: 1_")
        self.post(s, "second")          # the caller does not wait for the sysop
        self.asks(bbs, "\r", "Any key goes back to the messages.")
        rows = bbs.screen()
        self.assertRegex(rows[self.MESSAGES], rf"^ MESSAGE 1, by ANNA, {TestSession.DATE}$")
        self.assertEqual(rows[self.MESSAGES + 1], " Subject: long")
        self.assertEqual(rows[self.MESSAGES + 2:29],
                         [" " + f"{k} ".ljust(78, "ø") for k in range(1, 19)] + [" last"])
        self.post(s, "third")
        self.assertEqual(bbs.screen()[self.MESSAGES + 1:29], rows[self.MESSAGES + 1:29])
        self.asks(bbs, " ", "")
        rows = self.shows(bbs, "^    3  .*third$", self.MESSAGES + 3)
        self.assertEqual(rows[self.LOG], " LOG")
        self.no_errors(bbs)

    def test_read_in_pages(self) -> None:
        """With 3 channels there are rows for 17 of the 20 lines."""
        bbs = self.open('@SET NCH = 3\r@START BN(1) = 20: FOR K = 1 TO 20: BD$(1, K) = STR$(K): NEXT K\r'
                        '@READY PROCPOST(1, "BO", "x")\r')
        self.asks(bbs, "r1\r", "Any key shows the rest of the message.")
        self.assertEqual(bbs.screen()[28], " 17")
        self.asks(bbs, " ", "Any key goes back to the messages.")
        self.assertEqual(bbs.screen()[12:16], [" 18", " 19", " 20", ""])
        self.asks(bbs, " ", "")
        rows = self.shows(bbs, "^ MESSAGES", self.MESSAGES + 2)
        self.assertEqual(rows[5:10], [f" {k}  " + rows[4 + k][4:] for k in range(1, 5)] + [""])
        self.no_errors(bbs)

    def test_throw_out(self) -> None:
        bbs = self.open()
        self.asks(bbs, "t1\r", "There is no caller on channel 1.")
        self.asks(bbs, "t2\r", "There is no caller on channel 2.")
        self.asks(bbs, "t3\r", "There is no channel 3.")
        self.asks(bbs, "t0\r", "There is no channel 0.")
        told = "\r\nThe sysop has ended your call. Goodbye.\r\n"
        s = self.login(bbs)
        self.asks(bbs, "t1", "Throw out channel: 1_")
        bbs.type("\r")
        self.assertEqual(self.rest(s), told)
        s.close()
        self.event(bbs, "1", bbs.caller, "thrown out by the sysop")
        s = self.login(bbs)
        self.ask(s, "p", "Subject: ")
        self.ask(s, "half", " 1: ")
        self.ask(s, "text", " 2: ")
        # On channel 2 when the first is still closing
        rows = self.shows(bbs, r"^ \d  writing    ANNA ")
        bbs.type(f"t{next(row for row in rows if '  writing ' in row)[1]}\r")
        self.assertEqual(self.rest(s), told)
        s.close()
        self.assertEqual(self.enter(self.call(bbs), "bo"),
                         "Welcome, BO. There are 0 messages. Type ? for help.\r\n")
        self.no_errors(bbs)

    def test_two_ports(self) -> None:
        """Both ports in the first row, and T for a caller on channel 4."""
        bbs = self.open("@SET NCH = 3: SPORT = 2222\r")
        self.shows(bbs, r" port 2323, 2222 +\d{4}-", 0)
        a = self.login(bbs)
        self.shows(bbs, "^ 2  menu       ANNA ", 6)
        b = self.login(bbs, "bo")
        self.shows(bbs, "^ 4  menu       BO ", 8)
        self.asks(bbs, "t4\r", "")
        self.assertEqual(self.rest(b), "\r\nThe sysop has ended your call. Goodbye.\r\n")
        self.event(bbs, "4", bbs.caller, "thrown out by the sysop")
        self.ask(a, "l")
        self.no_errors(bbs)

    def test_three_callers(self) -> None:
        """Each has a row, T ends one of them, and Q counts them."""
        bbs = self.open("@SET NCH = 3\r")
        rows = self.shows(bbs, "^ MESSAGES", self.MESSAGES + 2)
        self.assertEqual(rows[2:10], [" SESSIONS".ljust(57) + "on 0 of 3, today 0", rows[3], rows[4],
                                     " 1  free", " 2  free", " 3  free", " 4  free", ""])
        a, b = self.login(bbs), self.login(bbs, "bo")
        c = self.call(bbs)
        self.ask(a, "l")
        self.ask(b, "p", "Subject: ")
        self.shows(bbs, "^ 1  menu       ANNA .* L$", 5)
        self.shows(bbs, "^ 2  writing    BO .* P$", 6)
        self.shows(bbs, f"^ 3  name {{24}}{re.escape(bbs.caller)} ", 7)
        self.shows(bbs, "on 3 of 3, today 3$", 2)
        self.asks(bbs, "t4\r", "There is no caller on channel 4.")
        self.asks(bbs, "t5\r", "There is no channel 5.")
        bbs.type("t2\r")
        self.assertEqual(self.rest(b), "\r\nThe sysop has ended your call. Goodbye.\r\n")
        b.close()
        self.event(bbs, "2", bbs.caller, "thrown out by the sysop")
        self.shows(bbs, "^ 2  free$", 6)
        self.shows(bbs, "on 2 of 3, today 3$", 2)
        self.assertIn("Welcome, CARL. ", self.enter(c, "carl"))
        self.assertEqual(self.post(a, "still here"), "Message 1 is posted.\r\n")
        self.asks(bbs, "q", "Callers are on: 2. Stop the server (Y/N)? _")
        self.asks(bbs, "n", "")
        self.no_errors(bbs)

    def test_throw_out_stuck(self) -> None:
        """A caller who takes no output is leaving up to TCLOSE."""
        bbs = self.open("@SET TCLOSE = 3E6\r")
        s = self.login(bbs)
        self.post(s, "long", *["x" * 78] * 19)
        s.sendall(b"q\r\n")
        self.rest(s)
        s.close()
        self.shows(bbs, "^ 1  free$", 5)
        time.sleep(0.5)
        bbs.connect(Stuck(b"bo\r\n" + REGISTER + b"r 1\r\n", b"Subject: long"))
        self.event(bbs, "1", bbs.caller, "read message 1")
        bbs.type("t1\r")
        self.shows(bbs, "^ 1  leaving    BO ", 5)
        self.asks(bbs, "t1\r", "The caller on channel 1 is leaving already.")
        self.shows(bbs, "^ 1  free$", 5)
        self.event(bbs, "1", bbs.caller, "gone, reset")
        self.login(bbs, "carl")
        self.no_errors(bbs)

    def test_delete(self) -> None:
        bbs = self.open()
        s = self.login(bbs)
        for subject in ("one", "two " + "å" * 70, "three"):
            self.post(s, subject, "text")
        question = 'Delete message 2, "two ' + "å" * 34 + '", by ANNA (Y/N)? _'
        for key in ("n", "\x1b"):       # and other keys are no answer
            self.asks(bbs, "d2\r", question)
            self.asks(bbs, "x5\r", question)
            self.asks(bbs, key, "")
        self.assertIn("There are 3 ", self.again(s, bbs))
        s = self.login(bbs)
        self.asks(bbs, "d2\r", question)
        self.asks(bbs, "y", "")
        self.event(bbs, "-", "sysop", "deleted message 2")
        for _ in range(2):              # also after a restart
            rows = self.shows(bbs, "3, deleted 1$", self.MESSAGES)
            self.assertRegex(rows[self.MESSAGES + 4], r"^    2  \S+ \S+ ANNA +0  \(deleted\)$")
            self.assertEqual([row.split()[0] for row in self.ask(s, "l").split("\r\n")[1:-1]], ["3", "1"])
            self.assertEqual(self.ask(s, "r 2"), "There is no message 2.\r\n")
            self.asks(bbs, "d2\r", "Message 2 is deleted already.")
            self.asks(bbs, "r2\r", "There is no message 2.")
            self.no_errors(bbs)
            s.sendall(b"q\r\n")
            self.rest(s)
            s.close()
            self.shows(bbs, "free$", 5)
            self.stop(bbs)
            bbs.console = ""
            bbs.type("RUN\r")
            self.shows(bbs, "^" + self.KEYS, 30)
            s = self.call(bbs)
            self.assertIn("There are 2 messages", self.enter(s, "bo"))
        self.asks(bbs, "d3\r", 'Delete message 3, "three", by ANNA (Y/N)? _')
        self.asks(bbs, "y", "")         # the latest, whose number is not used again
        self.assertEqual(self.post(s, "four"), "Message 4 is posted.\r\n")

    def again(self, s: socket.socket, bbs: LinkedBbs) -> str:
        """What the next caller is told, who then leaves."""
        s.close()
        self.shows(bbs, "free$", 5)
        s = self.call(bbs)
        answer = self.enter(s, "bo")
        s.close()
        self.shows(bbs, "free$", 5)
        return answer

    def test_numbers(self) -> None:
        """Numbers that are not there, and the keys that edit one."""
        bbs = self.open()
        for key in "dr":
            self.asks(bbs, key + "99\r", "There is no message 99.")
            self.asks(bbs, key + "0\r", "There is no message 0.")
            self.asks(bbs, key + "123456\r", "There is no message 12345.")
        for keys in ("r\r", "r1\x1b", "d1\x1b[D", "t\x1b"):
            self.asks(bbs, keys, "")
        self.asks(bbs, "r12\x7f\x7f\x083x", "Read message: 3_")
        self.asks(bbs, "\x1b", "")
        self.asks(bbs, "\x1b[D", "")    # a cursor key is no command
        self.no_errors(bbs)

    def user(self, bbs: LinkedBbs, n: int, text: str) -> None:
        """Waits until row n of the users has the text behind the name."""
        self.shows(bbs, text + "$", self.MESSAGES + 2 + n)

    def test_users(self) -> None:
        """The list, its pages, and the ways to the other views."""
        bbs = self.open('@SET NCH = 2\r@READY FOR K = 1 TO 8: PROCPUTUSER("USER" + STR$(K), TIME$, "U", 1, '
                        'FNSALT$, STRING$(64, "0")): NEXT K\r')
        at = self.MESSAGES + 1
        self.login(bbs)
        bbs.type("u")
        rows = self.shows(bbs, "^ USERS" + " " * 51 + "9 of 100, locked 0$", at)
        self.assertEqual(rows[at + 1], "   NO  NAME             REGISTERED        STATE    WRONG")
        self.shows(bbs, "^" + self.USER_KEYS, 30)
        rows = self.shows(bbs, "^    6  USER6 ", at + 8)
        self.assertRegex(rows[at + 3], r"^    1  USER1            \d{4}-\d\d-\d\d \d\d:\d\d               0$")
        for _ in range(2):              # there is no third page
            bbs.type("n")
            rows = self.shows(bbs, r"^    9  ANNA             \S+ \S+  on           0$", at + 5)
            self.assertEqual(rows[at + 6:at + 9], ["", "", ""])
        s = self.call(bbs)
        self.ask(s, "anna", "Password: ")
        s.sendall(b"wrong one\r\n")
        self.shows(bbs, "^    9  ANNA .* on           1$", at + 5)
        for _ in range(2):
            bbs.type("p")
            self.shows(bbs, "^    1  USER1 ", at + 3)
        bbs.type("l")
        self.shows(bbs, "^ LOG$", at)
        self.shows(bbs, "^" + self.KEYS, 30)
        bbs.type("u")
        self.shows(bbs, "^ USERS ", at)
        self.asks(bbs, "t2", "Throw out channel: 2_")
        self.asks(bbs, "\x1b", "")
        self.asks(bbs, "q", "Callers are on: 2. Stop the server (Y/N)? _")
        self.asks(bbs, "n", "")
        bbs.type("u")
        self.shows(bbs, "^ MESSAGES ", at)
        self.no_errors(bbs)

    def test_forums(self) -> None:
        """The list, and D and R in the second forum, while a caller is there."""
        bbs = self.open('@SET NCH = 2\r@START APPEND#1, FORUM$: PRINT#1, "2|Caf" + CHR$(233): '
                        'PRINT#1, "8|" + STRING$(30, "x"): DCLOSE#1\r')
        at = self.MESSAGES + 1
        self.shows(bbs, "^" + " MESSAGES in 1 The wall".ljust(57) + "0, deleted 0$", at)
        s = self.call(bbs)
        s.sendall(b"anna\r\n" + REGISTER + b"p\r\nfirst\r\n.\r\nf 2\r\np\r\nsecond\r\n.\r\np\r\nthird\r\n.\r\n")
        self.until(s, "Message 2 is posted.\r\n\r\n2 Café> ")
        self.shows(bbs, "^    1  .* first$", at + 3)
        self.assertEqual(bbs.screen()[at + 4], "")
        bbs.type("f")
        self.shows(bbs, "^" + self.FORUM_KEYS, 30)
        rows = self.shows(bbs, r"^    8  x{30}         0        0  \w+08\.MSG$", at + 10)
        self.assertEqual(rows[at], " FORUMS".ljust(57) + "3 of 8")
        self.assertEqual(rows[at + 1], "   NO  NAME                            MESSAGES  DELETED  FILE")
        self.assertRegex(rows[at + 3], r"^    1  The wall                               1        0  \w+\.MSG$")
        self.assertEqual(rows[at + 4], "    2  Café                                   2        0  " + self.SECOND)
        self.assertEqual(rows[at + 5], "    3")
        self.assertEqual(rows[at + 12], " LOG")
        for n in (0, 3, 9, 99):
            self.asks(bbs, f"s{n}\r", f"There is no forum {n}.")
        self.asks(bbs, "s2", "Show forum: 2_")
        bbs.type("\r")
        self.shows(bbs, "^" + " MESSAGES in 2 Café".ljust(57) + "2, deleted 0$", at)
        self.shows(bbs, "^    2  .* third$", at + 3)
        self.asks(bbs, "d1\r", 'Delete message 1, "second", by ANNA (Y/N)? _')
        self.asks(bbs, "y", "")
        self.event(bbs, "-", "sysop", "deleted message 2/1")
        self.shows(bbs, r"^    1  .*\(deleted\)$", at + 4)
        self.assertEqual(self.ask(s, "r 1", "\r\n2 Café> "), "There is no message 1.\r\n")
        self.ask(s, "f 1", "\r\n1 The wall> ")
        self.assertIn("Subject: first\r\n", self.ask(s, "r 1", "\r\n1 The wall> "))
        self.asks(bbs, "r2\r", "Any key goes back to the messages.")
        self.assertEqual(bbs.screen()[at + 1], " Subject: third")
        self.asks(bbs, " ", "")
        for key, title in (("f", "FORUMS"), ("u", "USERS"), ("f", "FORUMS"), ("l", "LOG"), ("f", "FORUMS"),
                           ("f", "MESSAGES in 2 Café")):
            bbs.type(key)
            self.shows(bbs, f"^ {title}", at)
        self.shows(bbs, "^" + self.KEYS, 30)
        self.no_errors(bbs)

    def forum_file(self) -> str:
        return subprocess.run(["mtype", "-i", self.card, "::NICE/BBS/FORUMS.TXT"],
                              check=True, capture_output=True).stdout.decode("latin-1")

    def test_edit_forums(self) -> None:
        """A forum is made, renamed, hidden, and comes back, while a caller is on."""
        bbs = self.open("@SET NCH = 2\r")
        at = self.MESSAGES + 1
        s = self.login(bbs)
        bbs.type("f")
        self.shows(bbs, "^" + self.FORUM_KEYS, 30)
        for n in ("0", "9", "12"):
            self.asks(bbs, f"e{n}\r", "A forum has a number from 1 to 8.")
        self.asks(bbs, "e2", "Name of forum number: 2_")
        self.asks(bbs, "\r", "Name of forum 2: _")
        self.asks(bbs, " Quiz \xe6\xd8\xe5 xy\x7f\x08", "Name of forum 2:  Quiz æØå _")
        self.assertEqual(self.ask(s, "f 2"), "There is no forum 2.\r\n")  # served meanwhile
        self.asks(bbs, "\x1b[D\x1b[A\t!\x9b", "Name of forum 2:  Quiz æØå !_")
        self.asks(bbs, "\r", "Forum 2 is now Quiz æØå !.")
        self.event(bbs, "-", "sysop", "forum 2 is now Quiz æØå !")
        self.shows(bbs, "^    2  Quiz æØå !  ", at + 4)
        one, two = "\r\n1 The wall> ", "\r\n2 Quiz æØå !> "
        self.ask(s, "f 2", two)
        self.ask(s, "p", "Subject: ")
        self.ask(s, "kept", " 1: ")
        self.ask(s, ".", two)
        self.asks(bbs, "e2\r", "Name of forum 2: Quiz æØå !_")
        self.asks(bbs, "\x7f" * 11, "Name of forum 2: _")
        self.asks(bbs, "y" * 32, f"Name of forum 2: {'y' * 30}_")
        self.asks(bbs, "\x1b", "")       # dropped
        self.asks(bbs, "e2\r", "Name of forum 2: Quiz æØå !_")
        self.asks(bbs, "\r", "")         # not changed
        self.asks(bbs, "e2\r" + "\x7f" * 11 + "Two\r", "Forum 2 is now Two.")
        self.assertIn("kept", self.ask(s, "l", "\r\n2 Two> "))
        self.asks(bbs, "s2\r", "")
        self.shows(bbs, "^ MESSAGES in 2 Two", at)
        bbs.type("f")
        self.asks(bbs, "e2\r\x7f\x7f\x7f\r", "Hide forum 2 Two (Y/N)? _")
        self.asks(bbs, "n", "")
        self.asks(bbs, "e2\r\x7f\x7f\x7f\ry", "Forum 2 is hidden.")
        self.shows(bbs, "^    2$", at + 4)
        self.assertEqual(self.ask(s, "r 1"), "The sysop has hidden this forum. You are in The wall now.\r\n")
        self.assertEqual(self.ask(s, "r 1"), "There is no message 1.\r\n")
        self.asks(bbs, "e1\r" + "\x7f" * 8 + "\r", "The last forum cannot be hidden.")
        bbs.type("f")                   # the sysop's forum was the hidden one
        self.shows(bbs, "^ MESSAGES +0, deleted 0$", at)
        bbs.type("f")
        self.asks(bbs, "e2\rThree\r", "Forum 2 is now Three.")
        self.shows(bbs, "^    2  Three +1        0  ", at + 4)
        self.assertEqual(self.ask(s, "f 2", "\r\n2 Three> "), "Three: There is 1 message.\r\n")
        self.ask(s, "f 1", one)
        self.no_errors(bbs)
        s.sendall(b"q\r\n")
        self.rest(s)
        s.close()
        self.shows(bbs, "free$", 5)
        self.stop(bbs)
        bbs.console = ""
        bbs.type("RUN\r")
        self.shows(bbs, "^" + self.KEYS, 30)
        s = self.call(bbs)
        s.sendall(b"anna\r\n" + PASSWORD.encode() + b"\r\nf 2\r\n")
        self.until(s, "Three: There is 1 message.\r\n\r\n2 Three> ")
        s.sendall(b"q\r\n")
        self.rest(s)
        s.close()
        self.shows(bbs, "free$", 5)
        self.stop(bbs)
        self.assertEqual(self.forum_file(), "2|Quiz æØå !\n2|Two\n2|\n2|Three\n")

    def test_hide_while_writing(self) -> None:
        """A post that was begun is saved, and a caller at the password gets
        into a forum that is there."""
        bbs = self.open('@SET NCH = 2\r@START APPEND#1, FORUM$: PRINT#1, "2|Two": DCLOSE#1\r')
        s, other = self.call(bbs), self.call(bbs)
        s.sendall(b"anna\r\n" + REGISTER + b"p\r\nin one\r\n")
        self.until(s, " 1: ")
        self.ask(other, "bo", "(Y/N)? ")
        bbs.type("f")
        self.asks(bbs, "e1\r" + "\x7f" * 8 + "\ry", "Forum 1 is hidden.")
        self.ask(s, "a line", " 2: ")
        moved = "The sysop has hidden this forum. You are in Two now.\r\n"
        self.assertEqual(self.ask(s, "."), "Message 1 is posted.\r\n" + moved)
        self.assertEqual(self.ask(s, "l"), "There are no messages yet. P posts one.\r\n")
        other.sendall(REGISTER)
        self.assertNotIn("hidden", self.until(other, "\r\n> "))
        self.ask(other, "p", "Subject: ")
        self.ask(other, "in two", " 1: ")
        self.ask(other, ".")
        self.asks(bbs, "e1\rAgain\r", "Forum 1 is now Again.")
        self.ask(s, "f 1", "\r\n1 Again> ")
        self.assertIn("  in one\r\n", self.ask(s, "l", "\r\n1 Again> "))
        self.assertIn("Subject: in two\r\n", self.ask(other, "r 1", "\r\n2 Two> "))
        self.no_errors(bbs)

    def test_edit_forums_fails(self) -> None:
        """Nothing changes then, and it works again with the card."""
        bbs = self.open('@START A$ = FORUM$: FORUM$ = "NONE/X"\r'
                        '@COMMAND IF C$ = "BACK" THEN FORUM$ = A$: ENDPROC\r')
        s = self.login(bbs)
        bbs.type("f")
        self.asks(bbs, "e2\rTwo\r", "The card failed. The forums cannot be changed now.")
        self.shows(bbs, "^    2$", self.MESSAGES + 4)
        self.assertEqual(self.ask(s, "f 2"), "There is no forum 2.\r\n")
        self.ask(s, "back")
        self.asks(bbs, "e2\rTwo\r", "Forum 2 is now Two.")
        self.ask(s, "f 2", "\r\n2 Two> ")

    def seen_file(self) -> str:
        return subprocess.run(["mtype", "-i", self.card, "::NICE/BBS/SEEN.TXT"],
                              check=True, capture_output=True).stdout.decode("latin-1")

    def test_marks_kept(self) -> None:
        """After Q, a hang-up, a lost connection, the idle limit, a second login,
        and a stop of the server, each followed by a restart."""
        bbs = self.open("@SET NCH = 2\r" + TestForum.MESSAGES.replace("TO 2", "TO 1")
                        + '@COMMAND IF C$ = "OLD" THEN TL(N) = TI - IDLE * 60000000 - 1: ENDPROC\r')
        names = ("anna", "bo", "carl", "dan", "eve", "fred")
        calls = {}
        for name in names:
            calls[name] = s = self.call(bbs)
            self.assertIn("There are 3 messages, 3 of them new.", self.enter(s, name))
            self.assertEqual(self.ask(s, "n *"), "All messages in The wall are marked as seen.\r\n")
            if name == "anna":
                s.sendall(b"q\r\n")
                self.rest(s)
            elif name == "bo":
                s.close()
                self.event(bbs, r"\d", bbs.caller, "hung up")
            elif name == "carl":
                s.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
                s.close()
                self.event(bbs, r"\d", bbs.caller, "lost, reset by the caller")
            elif name == "dan":
                again = self.call(bbs)
                self.assertIn("There are 3 messages. ", self.enter(again, "dan"))
                self.rest(s)
                again.sendall(b"q\r\n")
                self.rest(again)
            elif name == "eve":
                s.sendall(b"old\r")       # an LF later would be input, and reset the time
                self.assertIn("You were idle for too long. Goodbye.", self.rest(s))
            self.shows(bbs, f"on {int(name == 'fred')} of 2")
        self.asks(bbs, "q", "Callers are on: 1. Stop the server (Y/N)? _")
        bbs.type("y")
        self.assertTrue(bbs.wait(r"^The server is stopped\nREADY\.$"), bbs.console)
        bbs.console = ""
        bbs.type("RUN\r")
        self.shows(bbs, "^" + self.KEYS, 30)
        for name in names + ("gus",):
            s = self.call(bbs)
            welcome = self.enter(s, name)
            self.assertIn("There are 3 messages, 3 of them new." if name == "gus" else "There are 3 messages. ",
                          welcome, name)
            s.sendall(b"q\r\n")
            self.rest(s)
        self.no_errors(bbs)
        # The calls after the restart moved no mark. On the board this closes the link.
        self.assertEqual(re.findall(r"^@1\|(\w+)\|[\d: -]+\|(.*)$", self.seen_file(), re.M),
                         [(name.upper(), "1:3") for name in names])

    def test_lock(self) -> None:
        """A locked user's call ends, and no password lets them in, also
        after a restart, until they are unlocked."""
        bbs = self.open("@SET NCH = 2\r")
        s, other = self.login(bbs), self.login(bbs, "bo")
        bbs.type("u")
        self.asks(bbs, "k0\r", "There is no user 0.")
        self.asks(bbs, "k3\r", "There is no user 3.")
        self.asks(bbs, "k1", "Lock or unlock user: 1_")
        self.asks(bbs, "\r", "ANNA is locked.")
        self.assertEqual(self.rest(s), "\r\nThe sysop has locked your account. Goodbye.\r\n")
        s.close()
        self.shows(bbs, "2 of 100, locked 1$", self.MESSAGES + 1)
        self.shows(bbs, "^    1  ANNA .* locked       0$", self.MESSAGES + 4)
        self.event(bbs, "-", "sysop", "locked ANNA")
        self.assertIn("There are no messages", self.ask(other, "l"))
        other.sendall(b"q\r\n")
        self.rest(other)
        other.close()
        self.shows(bbs, "on 0 of 2", 2)
        for again in (False, True):
            s = self.call(bbs)
            self.ask(s, "anna", "Password: ")
            s.sendall(PASSWORD.encode() + b"\r\n")
            self.assertEqual(self.rest(s), "\r\nThis account is locked. Goodbye.\r\n")
            s.close()
            self.shows(bbs, "on 0 of 2", 2)
            if not again:
                self.stop(bbs)
                bbs.console = ""
                bbs.type("RUN\r")
                self.shows(bbs, "^" + self.KEYS, 30)
        bbs.type("u")
        self.asks(bbs, "k1\r", "ANNA is unlocked.")
        self.login(bbs)
        self.shows(bbs, "^    1  ANNA .* on           0$", self.MESSAGES + 4)
        self.no_errors(bbs)

    def test_new_password(self) -> None:
        """The sysop's C: the bottom row alone has the password, up to the
        next key, and a caller is served while its hash is made."""
        bbs = self.open("@SET NCH = 2\r@SET ITER = 1\r"
                        '@COMMAND IF C$ = "SLOW" THEN ITER = 200: ENDPROC\r')
        self.login(bbs).close()
        s = self.login(bbs, "bo")
        self.ask(s, "slow")
        bbs.type("u")
        self.asks(bbs, "c9\r", "There is no user 9.")
        self.asks(bbs, "c1", "New password for user: 1_")
        self.asks(bbs, "\r", "Give ANNA a new password (Y/N)? _")
        self.asks(bbs, "n", "")
        self.asks(bbs, "c1\r", "Give ANNA a new password (Y/N)? _")
        self.asks(bbs, "y", "A new password for ANNA is made ...")
        bbs.type("k")                   # this key is dropped
        asked = time.monotonic()
        self.ask(s, "l")
        self.assertLess(time.monotonic() - asked, 1)
        # A look at the screen slows the hash, and of 600 iterations it then took
        # longer than the wait below on a loaded PC
        time.sleep(4)
        pattern = "^ The new password of ANNA is ([a-z2-9]{10}) until the next key.$"
        row = self.shows(bbs, pattern, 31)[31]
        password = cast("re.Match[str]", re.match(pattern, row)).group(1)
        self.event(bbs, "-", "sysop", "gave ANNA a new password")
        self.assertEqual("\n".join(bbs.screen()).count(password), 1)
        self.asks(bbs, "n", "")
        self.assertNotIn(password, "\n".join(bbs.screen()))
        a = self.call(bbs)
        self.ask(a, "anna", "Password: ")
        self.assertEqual(self.ask(a, PASSWORD, "Password: "), TestLogin.WRONG)
        self.assertIn("Welcome, ANNA. ", self.ask(a, password))
        for c in (a, s):
            c.sendall(b"q\r\n")
            self.rest(c)
            c.close()
        self.shows(bbs, "on 0 of 2", 2)
        self.no_errors(bbs)
        self.stop(bbs)
        self.assertNotIn(password, self.log_file())

    def test_users_fail(self) -> None:
        """K and C change nothing when the file cannot be read or written."""
        bbs = self.open('@COMMAND IF C$ = "AWAY" THEN USER$ = "NONE/X": UOK = 0: ENDPROC\r')
        s = self.login(bbs)
        self.ask(s, "away")
        bbs.type("u")
        self.shows(bbs, "^ The users cannot be read$", self.MESSAGES + 3)
        for key in "kc":
            self.asks(bbs, key + "1\r", "The card failed. The users cannot be read or changed now.")
            self.asks(bbs, key, {"k": "Lock or unlock", "c": "New password for"}[key] + " user: _")
            self.asks(bbs, "\x1b", "")
        self.assertNotIn("is full", "\n".join(bbs.screen()))
        self.assertIn("There are no messages", self.ask(s, "l"))

    def test_quit(self) -> None:
        """Q asks while a caller is on, and CTRL-C does not."""
        bbs = self.open()
        s = self.login(bbs)
        self.asks(bbs, "q", "Callers are on: 1. Stop the server (Y/N)? _")
        self.asks(bbs, "n", "")
        self.ask(s, "?")
        self.asks(bbs, "q", "Callers are on: 1. Stop the server (Y/N)? _")
        bbs.type("y")
        self.assertTrue(bbs.wait(r"^The server is stopped\nREADY\.$"), bbs.console)
        bbs.console = ""
        bbs.type("RUN\r")
        self.shows(bbs, "^" + self.KEYS, 30)
        self.login(bbs)
        bbs.type("\x03")
        self.assertTrue(bbs.wait(r"^(The server is stopped|Break in \d+\n.*)\nREADY\.$"), bbs.console)

    def test_log_file(self) -> None:
        bbs = self.open()
        s = self.login(bbs, "søren")
        s.close()
        self.event(bbs, "1", bbs.caller, "hung up")
        self.stop(bbs)
        who = f"{bbs.caller:15}"
        events = [line[19:] for line in self.log_file().splitlines()]
        self.assertEqual(events, ["  -  board            started, V0.7", f"  1  {who}  connected",
                                  f"  1  {who}  registered SØREN", f"  1  {who}  logged in as SØREN", f"  1  {who}  hung up",
                                  "  -  sysop            stopped the server"])
        self.assertRegex(self.log_file(), r"^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d  -")

    def test_log_file_fails(self) -> None:
        """The log says so once, and what it could not write is written later."""
        bbs = self.open('@SET LOGF$ = "NONE/X"\r'
                        '@COMMAND IF C$ = "BACK" THEN LOGF$ = "' + self.FILE + '": WT = 0: ENDPROC\r')
        s = self.login(bbs)
        self.event(bbs, "-", "board", "NONE/X cannot be written")
        time.sleep(2)
        self.ask(s, "r 1")
        time.sleep(2)
        rows = bbs.screen()
        self.assertEqual(len([row for row in rows if "cannot be written" in row]), 1)
        self.no_errors(bbs)
        self.ask(s, "back")
        s.close()
        self.event(bbs, "1", bbs.caller, "hung up")
        self.stop(bbs)
        self.assertIn("logged in as ANNA\n", self.log_file())

    def test_no_card(self) -> None:
        """The screen tells so, and does not try the card again by itself."""
        with open(SOURCE, encoding="ascii") as f:
            source = f.read().replace("\n", "\r")
        bbs = LinkedBbs("", keys='IP "10.0.0.9"\r' + source + ONE + "RUN\r")
        self.addCleanup(bbs.close)
        self.assertTrue(bbs.wait("^RUN$", TYPED), bbs.console[-500:])
        self.shows(bbs, "^ The messages cannot be read$", self.MESSAGES + 3)
        self.event(bbs, "-", "board", r"BBS\.LOG cannot be written")
        for key in "rd":
            self.asks(bbs, key + "1\r", "The card failed. The messages cannot be read or changed now.")
        errors = len([row for row in bbs.screen() if re.search(r" in \d+$", row)])
        time.sleep(2)
        rows = bbs.screen()
        self.assertEqual(len([row for row in rows if re.search(r" in \d+$", row)]), errors, rows)
        self.assertEqual(rows[self.LOG], " LOG")


class TestInternet(Server):
    """What a board on the Internet needs."""

    def test_no_warning(self) -> None:
        """A board on the LAN may leave the banner's line out."""
        bbs = self.start(LOAD + '@SET WARN$ = ""\rRUN\r')
        s = self.connect(bbs)
        banner = BANNER.replace(WARN, b"")
        self.assertEqual(get(s, len(banner)), banner)

    def test_two_addresses(self) -> None:
        """Callers from two addresses at once, each in the log with its own."""
        bbs = self.start()
        c = bbs.connect(Says(b"bo\r\n" + REGISTER), "10.0.0.3")
        s = self.login(bbs)
        self.until_got(c, b"Welcome, BO. ")
        self.assertRegex(self.ask(s, "w"), r"\r\nBO ")
        with bbs.peer.lock:
            c.send(b"w\r\n")
        self.until_got(c, b"\r\nANNA ")
        for ip, name in (("10.0.0.3", "BO"), (bbs.caller, "ANNA")):
            who = rf"  \d  {re.escape(f'{ip:15}')}  "
            self.assertTrue(bbs.wait(who + "connected$"), bbs.console)
            self.assertTrue(bbs.wait(who + f"registered {name}$"), bbs.console)

    def until_got(self, c: Conn, text: bytes) -> None:
        end = time.monotonic() + 10
        while text not in c.received:
            self.assertLess(time.monotonic(), end, c.received)
            time.sleep(0.02)

    def knock(self, bbs: Bbs, ip: str) -> bytes:
        """What a caller from ip gets up to the name or the close, after which
        it hangs up. A channel that has just closed may take a moment to
        listen, and the board is full until then, and the fourth channel
        closes with nothing sent when another one listens."""
        end = time.monotonic() + 10
        while True:
            c = bbs.connect(Script(), ip)
            while not (c.received.endswith(b"Your name: ") or c.got_fin):
                self.assertLess(time.monotonic(), end, (c.received, bbs.console))
                time.sleep(0.02)
            with bbs.peer.lock:
                c.close()
            if c.received and not c.received.startswith(FULL[:20]) or time.monotonic() > end:
                return c.received
            time.sleep(0.05)

    def test_sessions_of_an_address(self) -> None:
        """A third caller from one address is refused while two are on, and
        one from another address is not."""
        bbs = self.start(LOAD + "@SET ASES = 2: ACON = 1000\rRUN\r")
        self.login(bbs)
        b = self.login(bbs, "bo")
        s = self.connect(bbs)
        self.assertEqual(self.rest(s), SAME % 2)
        s.close()
        self.assertTrue(bbs.wait(r"  3  \S+ +refused, 2 callers from this address$"), bbs.console)
        self.assertEqual(self.knock(bbs, "10.0.0.3"), BANNER)
        self.ask(b, "q", "Goodbye, BO.\r\n")
        b.close()
        self.call(bbs)
        self.assertNotRegex(bbs.console, r" in \d+$")

    def test_connections_of_an_address(self) -> None:
        """After ACON in a minute an address is refused for the rest of it,
        with one line in the log, and another address is not. The first
        refused is told so, and the next ones get a reset. A caller turned
        away by a full board counts too."""
        bbs = self.start(LOAD + "@SET ASES = 3: ACON = 3\rRUN\r")
        start = time.monotonic()
        for k in range(1, 4):
            s = self.connect(bbs)
            self.assertEqual(get(s, len(BANNER)), BANNER)
            s.close()
            self.assertTrue(bbs.wait("hung up$", count=k), bbs.console)
            time.sleep(0.1)
        for k in range(3):              # then a reset at once, as of a flood
            s = self.connect(bbs)
            try:
                self.assertEqual(self.rest(s), MANY if k == 0 else "")
            except ConnectionResetError:
                self.assertGreater(k, 0)
            s.close()
            time.sleep(0.1)
        refused = r"  \d  \S+ +refused, more than 3 connections in a minute from this address$"
        self.assertEqual(len(re.findall(refused, bbs.console, re.M)), 1, bbs.console)
        self.assertNotIn("connected", bbs.console.split("hung up")[-1])
        time.sleep(0.5)                 # until the channels listen, as a full board counts too
        self.assertEqual(self.knock(bbs, "10.0.0.3"), BANNER, bbs.console)
        time.sleep(max(0.0, start + 61 - time.monotonic()))
        self.call(bbs)
        self.assertNotRegex(bbs.console, r" in \d+$")

    def test_table_full(self) -> None:
        """A new address takes the row of the oldest, whose count starts
        again."""
        bbs = self.start(LOAD + "@SET TMAX = 2: ASES = 3: ACON = 1\rRUN\r")
        for ip, answer in (("10.0.0.3", BANNER), ("10.0.0.3", MANY.encode()), ("10.0.0.4", BANNER),
                           ("10.0.0.5", BANNER), ("10.0.0.3", BANNER), ("10.0.0.5", MANY.encode())):
            self.assertEqual(self.knock(bbs, ip), answer, ip)
            time.sleep(1.5)             # RCLOSE, as a full board would count too
        self.assertNotRegex(bbs.console, r" in \d+$")

    def test_login_time(self) -> None:
        """One who does not log in in LOGIN seconds is logged off, and one
        who did stays on."""
        bbs = self.start(LOAD + "@SET LOGIN = 2\rRUN\r")
        s = self.call(bbs)
        start = time.monotonic()
        a = self.login(bbs)
        self.assertEqual(self.rest(s), "\r\nYou did not log in in time. Goodbye.\r\n")
        self.assertLess(time.monotonic() - start, 4)
        self.assertTrue(bbs.wait(r"  1  \S+ +no login in 2 seconds, logged off$"), bbs.console)
        time.sleep(max(0.0, start + 3 - time.monotonic()))
        self.assertIn("ANNA", self.ask(a, "w"))
        self.assertNotRegex(bbs.console, r" in \d+$")

    BARRED = "There were too many wrong passwords from your address.\r\nPlease try again later.\r\n"

    def test_wrong_of_an_address(self) -> None:
        """After AWRONG wrong passwords in an hour, an address gets no more
        questions for one, with one line in the log, and another one does."""
        bbs = self.start(LOAD + "@SET AWRONG = 4: PWAIT = 1E5\rRUN\r")
        self.login(bbs, "bo").close()
        s = self.call(bbs)
        self.ask(s, "bo", "Password: ")
        for _ in range(2):
            self.ask(s, "wrong", "Password: ")
        s.sendall(b"wrong\r\n")
        self.assertEqual(self.rest(s), "\r\nThat is not the password. Goodbye.\r\n")
        s.close()
        s = self.call(bbs)
        self.ask(s, "bo", "Password: ")
        s.sendall(b"wrong\r\n")
        self.assertEqual(self.rest(s), "\r\nThat is not the password.\r\n" + self.BARRED)
        s.close()
        s = self.call(bbs)
        s.sendall(b"bo\r\n")
        self.assertEqual(self.rest(s), self.BARRED)
        s.close()
        refused = r"  \d  \S+ +refused, 4 wrong passwords in an hour from this address$"
        self.assertTrue(bbs.wait(r"wrong password for BO$", count=4), bbs.console)
        self.assertEqual(len(re.findall(refused, bbs.console, re.M)), 1, bbs.console)
        c = bbs.connect(Says(f"bo\r\n{PASSWORD}\r\n".encode()), "10.0.0.3")
        self.until_got(c, b"Welcome, BO. ")
        self.assertNotRegex(bbs.console, r" in \d+$")

    def test_registrations(self) -> None:
        """AREG from an address in a day, and DREG on the board, after which
        the users that there are can still log in."""
        bbs = self.start(LOAD + "@SET AREG = 2: DREG = 3\rRUN\r")
        self.login(bbs).close()
        s = self.login(bbs, "bo")
        self.ask(s, "q", "Goodbye, BO.\r\n")
        s.close()
        s = self.call(bbs)
        self.assertEqual(self.ask(s, "carl", "Your name: "), "There is no user CARL, and your address can register no more\r\n"
                         "users today. Please try again tomorrow.\r\n")
        c = bbs.connect(Says(b"dora\r\n" + REGISTER), "10.0.0.3")
        self.until_got(c, b"Welcome, DORA. ")
        c = bbs.connect(Says(b"eve\r\n"), "10.0.0.4")
        self.until_got(c, b"There is no user EVE, and no more users can register today.\r\n"
                       b"Please try again tomorrow.\r\n")
        self.assertIn("Welcome, ANNA. ", self.enter(s, "anna"))
        self.assertEqual(len(re.findall("registered ", bbs.console)), 3, bbs.console)

    def test_registrations_at_once(self) -> None:
        """The limit of the day counts at the registration too, as two may
        have been asked at the same time."""
        bbs = self.start(LOAD + "@SET DREG = 1\rRUN\r")
        a, b = self.call(bbs), self.call(bbs)
        for s, name in ((a, "anna"), (b, "bo")):
            self.ask(s, name, "(Y/N)? ")
        self.assertIn("Welcome, ANNA. ", self.enter(a, "anna"))
        self.ask(b, "y", "Password: ")
        self.ask(b, PASSWORD, "Again: ")
        self.assertEqual(self.ask(b, PASSWORD, "Your name: "), "\r\nNo more users can register today.\r\n")

    def test_names_not_allowed(self) -> None:
        """NOREG$ has them, in any case."""
        bbs = self.start()
        s = self.call(bbs)
        for name in ("root", "Sysop", "ADMIN", "guest"):
            self.assertEqual(self.ask(s, name, "Your name: "),
                             f"There is no user {name.upper()}, and that name cannot be registered.\r\n")
        self.assertIn("Welcome, ROOTS. ", self.enter(s, "roots"))

    def test_posts_of_an_hour(self) -> None:
        """After UPOST, P and A are refused before the subject, and another
        user may still post."""
        bbs = self.start(LOAD + "@SET UPOST = 2\rRUN\r")
        s = self.login(bbs)
        for k in (1, 2):
            self.assertEqual(self.post(s, f"subject {k}", "text"), f"Message {k} is posted.\r\n")
        many = "You may post 2 messages in an hour. Please try again later.\r\n"
        for command in ("p", "a 1"):
            self.assertEqual(self.ask(s, command), many)
        self.assertEqual(self.post(self.login(bbs, "bo"), "subject 3", "text"), "Message 3 is posted.\r\n")

    def test_sequence_numbers(self) -> None:
        """The board's first sequence numbers of 100 connections: every bit
        is set in about half of them, which a counter or a clock is not."""
        bbs = self.start()
        firsts = []
        for _ in range(100):
            c = bbs.connect(Opens())
            end = time.monotonic() + 10
            while c.state != "CLOSED":
                self.assertLess(time.monotonic(), end, bbs.console)
                time.sleep(0.01)
            firsts.append(c.irs)
        self.assertEqual(len(set(firsts)), 100, firsts)
        for bit in range(32):
            self.assertTrue(20 <= sum(n >> bit & 1 for n in firsts) <= 80, (bit, firsts))


class TestHostile(Server):
    """Input that no caller who means well sends, and floods."""

    # The words that are free, printed once a second while no caller is on, with
    # those of the log's latest lines, whose length depends on what happened
    MEMORY = ('@START TQ = 0\r'
              '@ROUND IF TI > TQ AND UP(1) + UP(2) + UP(3) = 0 THEN TQ = TI + 1E6: M9 = FRE(0): '
              'FOR K9 = 0 TO LGN - 1: M9 += LEN(LG$(K9)): NEXT K9: PRINT "free"; M9\r')
    STATES = {"name": [], "question": [("newname", "(Y/N)? ")], "password": [("anna", "Password: ")],
              "new password": [("nobody", "(Y/N)? "), ("y", "Password: ")],
              "again": [("nobody", "(Y/N)? "), ("y", "Password: "), (PASSWORD, "Again: ")],
              "command": None, "subject": [("p", "Subject: ")], "body": [("p", "Subject: "), ("x", " 1: ")]}

    def free(self, bbs: Bbs) -> int:
        """The words free once no caller is on, from a line printed after now.
        On the debug link, with the heap's holes, which the line's sweep left
        when they are the same before it and after it."""
        n = len(re.findall(r"^free ?\d+$", bbs.console, re.M))
        self.assertTrue(bbs.wait(r"^free ?\d+$", 30, count=n + 2), bbs.console[-2000:])
        if not isinstance(bbs, LinkedBbs):
            return int(re.findall(r"^free ?(\d+)$", bbs.console, re.M)[-1])
        for _ in range(10):
            before, n = bbs.holes(), len(re.findall(r"^free ?\d+$", bbs.console, re.M))
            self.assertTrue(bbs.wait(r"^free ?\d+$", 30, count=n + 1), bbs.console[-2000:])
            if bbs.holes() == before:
                return int(re.findall(r"^free ?(\d+)$", bbs.console, re.M)[-1]) + before
        self.fail("the holes changed at each sweep")

    def junk(self, rnd: random.Random, n: int) -> bytes:
        """Bytes of each kind that the terminal's layer treats on its own."""
        kinds = [bytes(range(32, 127)), b"\r\n\0", b"\xff\xfa\xfb\xfc\xfd\xfe\xf0\xf4", b"\xc2\xc3\xe2\xf4\x9b",
                 bytes(range(128, 192)), bytes(range(1, 32)) + b"\x7f", bytes(range(192, 256))]
        return bytes(rnd.choice(rnd.choices(kinds, [8, 2, 2, 1, 1, 1, 1])[0]) for _ in range(n))

    def hostile(self, bbs: Bbs, rnd: random.Random) -> None:
        """Junk in each state of a session, sent while the answers are read,
        after which the caller is gone."""
        for state, lines in self.STATES.items():
            s = self.login(bbs) if state in ("command", "subject", "body") else self.call(bbs)
            for line, prompt in lines or []:
                self.ask(s, line, prompt)
            s.setblocking(False)
            for _ in range(10):
                try:
                    s.sendall(self.junk(rnd, 300))
                except (BlockingIOError, OSError):
                    break
                end = time.monotonic() + 0.05
                while time.monotonic() < end:
                    if select.select([s], [], [], 0.01)[0]:
                        try:
                            if not s.recv(65536):
                                break
                        except OSError:
                            break
            s.close()
            self.free(bbs)              # all are gone

    def test_junk(self) -> None:
        """In each state, twice: the server answers after it, has as many
        words free after the second time as after the first, and no error
        was trapped, so no frames were lost. The words free count the holes
        of the heap, read on the debug link, as their size depends on when
        the sweep came."""
        self.kind = LinkedBbs
        bbs = self.start(LOAD + self.MEMORY + "RUN\r")
        self.login(bbs).close()
        for _ in range(55):             # the log's latest lines are as many as they get
            self.call(bbs).close()
            time.sleep(0.05)
        frees = []
        for _ in range(2):
            self.hostile(bbs, random.Random(1))
            frees.append(self.free(bbs))
        self.assertEqual(frees[1], frees[0])
        self.assertGreater(frees[1], 4000)
        s = self.login(bbs, "bo")
        self.assertRegex(self.post(s, "after", "the junk"), r"^Message \d+ is posted.\r\n$")
        self.assertNotRegex(bbs.console, r" in \d+$")

    def test_endless_option(self) -> None:
        """A subnegotiation of telnet is passed over up to its end, however
        long, and LOGIN still ends a caller who never ends it."""
        bbs = self.start(LOAD + "@SET LOGIN = 4\rRUN\r")
        self.login(bbs).close()
        rnd = random.Random(2)
        s = self.call(bbs)
        s.sendall(b"\xff\xfa" + bytes(rnd.choices(range(255), k=3000)) + b"\xff\xf0")
        self.assertIn("Welcome, ANNA. ", self.enter(s, "anna"))
        s = self.call(bbs)
        start = time.monotonic()
        s.sendall(b"\xff\xfa")
        while time.monotonic() - start < 8 and not select.select([s], [], [], 0.2)[0]:
            s.sendall(bytes(rnd.choices(range(255), k=100)))
        self.assertIn("You did not log in in time. Goodbye.", self.rest(s))
        self.assertLess(time.monotonic() - start, 7)
        self.assertNotRegex(bbs.console, r" in \d+$")

    def test_slow(self) -> None:
        """A byte now and then keeps no caller on who has not logged in."""
        bbs = self.start(LOAD + "@SET LOGIN = 3\rRUN\r")
        s = self.call(bbs)
        start = time.monotonic()
        while time.monotonic() - start < 8 and not select.select([s], [], [], 0.5)[0]:
            s.sendall(b"a")
        self.assertEqual(self.rest(s), "\r\nYou did not log in in time. Goodbye.\r\n")
        self.assertLess(time.monotonic() - start, 6)

    def test_flood(self) -> None:
        """200 connections at once, each closed at once: a few lines in the
        log, and another address gets in after them."""
        bbs = self.start(LOAD + "@SET ASES = 2: ACON = 6\rRUN\r")
        for _ in range(200):
            try:
                socket.create_connection((bbs.host, bbs.port), timeout=10).close()
            except OSError:
                pass
        time.sleep(2)
        self.assertEqual(TestInternet.knock(cast(TestInternet, self), bbs, "10.0.0.3"), BANNER)
        events = re.findall(r"^\d\d:\d\d:\d\d  .*$", bbs.console, re.M)
        self.assertLess(len(events), 30, events)
        self.assertNotRegex(bbs.console, r" in \d+$")

    def test_flood_held(self) -> None:
        """30 connections that are held open, whose SYNs come again while no
        channel listens: the log has a few lines, and once they stop, another
        address gets in at once. While they come, it may not: NiceMon has 4
        connections in all, and only the router can limit the SYNs."""
        bbs = self.start(LOAD + "@SET ASES = 2: ACON = 6\rRUN\r")
        held = []
        for _ in range(30):
            try:
                held.append(socket.create_connection((bbs.host, bbs.port), timeout=10))
            except OSError:
                pass
            time.sleep(0.02)
        time.sleep(3)
        for s in held:
            s.close()
        with bbs.peer.lock:             # the peer's SYNs stop too
            for c in bbs.peer.conns:
                c.state = "CLOSED"
        events = re.findall(r"^\d\d:\d\d:\d\d  .*$", bbs.console, re.M)
        self.assertLess(len(events), 10, events)
        start = time.monotonic()
        self.assertEqual(TestInternet.knock(cast(TestInternet, self), bbs, "10.0.0.3"), BANNER)
        self.assertLess(time.monotonic() - start, 3)
        self.assertNotIn("gone, reset", bbs.console)
        self.assertNotRegex(bbs.console, r" in \d+$")

    def test_half_open(self) -> None:
        """Handshakes that are never done, on every channel, hold them for
        SYNWAIT, not for NiceMon's 45 s."""
        bbs = self.start()
        halves = [bbs.connect(Half(), f"10.0.0.{20 + k}") for k in range(4)]
        end = time.monotonic() + 10
        while sum(any(s.flags & 18 == 18 for s in c.log) for c in halves) < 4:
            self.assertLess(time.monotonic(), end, bbs.console)
            time.sleep(0.05)
        start = time.monotonic()
        self.assertEqual(TestInternet.knock(cast(TestInternet, self), bbs, "10.0.0.3"), BANNER)
        self.assertLess(time.monotonic() - start, 6)
        self.assertNotRegex(bbs.console, r" in \d+$")

    def test_telnet_options_first(self) -> None:
        """GNU telnet with a port of -N sends its options first, as on port
        23, and gets no answer to them but to ECHO and SGA, and a session as
        with any port: the BBS's echo, with no ^M, and no password (#3)."""
        telnet = shutil.which("telnet")
        if telnet is None:
            self.skipTest("no telnet")
        bbs = self.start()
        fd, tty = pty.openpty()
        self.addCleanup(os.close, fd)
        client = subprocess.Popen([telnet], stdin=tty, stdout=tty, stderr=tty, start_new_session=True)
        self.addCleanup(client.wait)
        self.addCleanup(client.kill)
        os.close(tty)
        screen = b""

        def until(text: bytes) -> None:
            nonlocal screen
            end = time.monotonic() + 10
            while not screen.endswith(text):
                self.assertLess(time.monotonic(), end, screen)
                if select.select([fd], [], [], 0.1)[0]:
                    screen += os.read(fd, 4096)

        until(b"telnet> ")
        os.write(fd, f"open {bbs.host} -{bbs.port}\r".encode())
        for prompt, line in ((b"Your name: ", b"anna"), (b"(Y/N)? ", b"y"), (b"Password: ", b"secret words"),
                             (b"Again: ", b"secret words"), (b"\r\n\r\n> ", b"w"), (b"\r\n\r\n> ", b"q")):
            until(prompt)
            time.sleep(0.2)
            os.write(fd, line + b"\r")
        until(b"Goodbye, ANNA.\r\n")
        self.assertIn(b"\r\nANNA ", screen)
        self.assertIn(b"Your name: anna\r\nThere is no user ANNA", screen)
        self.assertIn(b"> w\r\nName ", screen)
        self.assertNotIn(b"^M", screen)
        self.assertNotIn(b"secret", screen)
        self.assertNotRegex(bbs.console, r" in \d+$")


class TestClientMode(Server):
    """The records that a client gets after @CLIENT 1 (PLAN.md, V0.7)."""

    DATE = r"\d{4}-\d\d-\d\d \d\d:\d\d"

    def answer(self, s: socket.socket) -> List[str]:
        """The lines up to the @P that ends an answer, or up to the close."""
        data = b""
        while not re.search(rb"(^|\n)@P\|[^\n]*\r\n$", data):
            part = s.recv(4096)
            if not part:
                break
            data += part
        self.assertNotIn(b"\xff", data)
        return data.decode().split("\r\n")[:-1]

    def say(self, s: socket.socket, line: str) -> List[str]:
        s.sendall(line.encode() + b"\r\n")
        return self.answer(s)

    def client(self, bbs: Bbs, name: str = "anna") -> socket.socket:
        """A client that is logged in, and registered first if its name is new."""
        s = self.call(bbs)
        self.assertRegex("\n".join(self.say(s, "@CLIENT 1")), r"^\n@HELLO\|1\|V[\d.]+\|78\|20\|20\n@P\|1\|0\|0\|0\|$")
        state = self.say(s, name)[-1]
        if state == "@P|5|0|0|0|":
            self.assertEqual(self.say(s, "y")[-1], "@P|7|0|0|0|")
            self.assertEqual(self.say(s, PASSWORD), ["@P|8|0|0|0|"])
        else:
            self.assertEqual(state, "@P|6|0|0|0|")
        answer = self.say(s, PASSWORD)
        self.assertRegex(answer[0], f"^Welcome, {name.upper()}\\. There (is|are) .*\\.$")
        self.assertTrue(answer[-1].startswith("@P|2|1|"), answer)
        return s

    def send(self, s: socket.socket, subject: str, *body: str) -> List[str]:
        """A post, whose lines are sent all at once."""
        self.assertEqual(self.say(s, "p")[-1][:4], "@P|3")
        self.assertEqual([line[:4] for line in self.say(s, subject)], ["@P|4"])
        return self.say(s, "".join(f" {line}\r\n" for line in body) + ".")

    def test_session(self) -> None:
        """Post, list, read, and answer; a body with lines that would end or drop
        one, and one of 78 characters; and what a telnet caller sees of it."""
        bbs = self.start()
        s = self.client(bbs)
        body = [".", "/A", "", " @P|2|x", "\xe6" * 78]
        self.assertEqual(self.send(s, "a | b", *body), ["Message 1 is posted.", "@P|2|1|1|0|The wall"])
        self.assertEqual(self.say(s, "a 1"), ["Answer to message 1: Re: a | b", "@P|4|1|1|0|The wall"])
        self.assertEqual(self.say(s, " yes\r\n."), ["Message 2 is posted.", "@P|2|1|2|0|The wall"])
        rows = self.say(s, "l")
        self.assertRegex(rows[0], rf"^@M\|2\|{self.DATE}\|ANNA\|0\|Re: a \| b$")
        self.assertRegex(rows[1], rf"^@M\|1\|{self.DATE}\|ANNA\|0\|a \| b$")
        self.assertEqual(rows[2:], ["@O|0", "@P|2|1|2|0|The wall"])
        page = self.say(s, "r 1")
        self.assertRegex(page[0], rf"^@R\|1\|{self.DATE}\|ANNA\|0\|\|a \| b$")
        self.assertEqual(page[1:], ["@T| " + line for line in body] + ["@P|2|1|2|0|The wall"])
        self.assertRegex(self.say(s, "r 2")[0], rf"^@R\|2\|{self.DATE}\|ANNA\|1\|ANNA\|Re: a \| b$")
        self.assertEqual(self.say(s, "r 9"), ["There is no message 9.", "@P|2|1|2|0|The wall"])
        t = self.login(bbs, "bo")
        self.assertIn("\r\n.\r\n/A\r\n\r\n @P|2|x\r\n" + "\xe6" * 78 + "\r\n", self.ask(t, "r 1"))
        who = self.say(s, "w")
        self.assertRegex(who[0], r"^@W\|ANNA\|\d\d:\d\d:\d\d\|0:0\d\|menu$")
        self.assertRegex(who[1], r"^@W\|BO\|\d\d:\d\d:\d\d\|0:0\d\|menu$")
        self.assertEqual(len(who), 3)
        self.assertEqual(self.say(s, "q"), ["Goodbye, ANNA."])
        self.assertNotRegex(bbs.console, r" in \d+$")

    def test_new(self) -> None:
        """The new messages of another caller: in @P, @M, and @F, and N and N *;
        and a list that goes on at the message of @O."""
        bbs = self.start()
        s = self.client(bbs)
        self.assertEqual(self.say(s, "l"), ["There are no messages yet. P posts one.", "@P|2|1|0|0|The wall"])
        self.say(s, "n *")
        t = self.client(bbs, "bo")
        for k in range(1, 23):
            self.assertEqual(self.send(t, f"number {k}", "x")[0], f"Message {k} is posted.")
        self.assertEqual(self.say(s, "f"), ["@F|1|22|22|The wall", "@P|2|1|22|22|The wall"])
        rows = self.say(s, "n")
        self.assertRegex(rows[0], r"^@R\|1\|.*\|BO\|0\|\|number 1$")
        self.assertEqual(rows[1:], ["@T| x", "@P|2|1|22|21|The wall"])
        rows = self.say(s, "l")
        self.assertEqual([r.split("|")[1] for r in rows[:20]], [str(k) for k in range(22, 2, -1)])
        self.assertEqual({r.split("|")[4] for r in rows[:20]}, {"1"})
        self.assertEqual(rows[20:], ["@O|2", "@P|2|1|22|21|The wall"])
        rows = self.say(s, "l 2")
        self.assertEqual([r.split("|")[4] for r in rows[:2]], ["1", "0"])
        self.assertEqual(self.say(s, "n *")[1:], ["@P|2|1|22|0|The wall"])

    def test_body(self) -> None:
        """A line with no blank, more lines than BMAX, and a post that is dropped."""
        bbs = self.start()
        s = self.client(bbs)
        self.say(s, "p")
        self.say(s, "x" * 79)
        self.assertEqual(self.say(s, "oops"), ["A line of a body starts with a blank.", "@P|4|1|0|0|The wall"])
        answer = self.say(s, "".join(f" {k}\r\n" for k in range(25)) + ".")
        self.assertEqual(answer, ["Message 1 is posted.", "@P|2|1|1|0|The wall"])
        page = self.say(s, "r 1")
        self.assertTrue(page[0].endswith("||" + "x" * 78), page[0])
        self.assertEqual(page[1:-1], [f"@T| {k}" for k in range(20)])
        self.say(s, "p")
        self.say(s, "gone")
        self.assertEqual(self.say(s, " x\r\n/A"), ["The message is dropped.", "@P|2|1|1|0|The wall"])

    def test_passwords(self) -> None:
        """A wrong password, whose @P comes after the wait, a change, and the names
        that start the mode or do not."""
        bbs = self.start(LOAD + "@SET PWAIT = 1000000\rRUN\r")
        s = self.client(bbs)
        self.assertEqual(self.say(s, "c"), ["@P|6|1|0|0|The wall"])
        self.assertEqual(self.say(s, "wrong one"), ["That is not the password.", "@P|6|1|0|0|The wall"])
        self.assertEqual(self.say(s, PASSWORD)[-1], "@P|7|1|0|0|The wall")
        self.assertEqual(self.say(s, "another one"), ["@P|8|1|0|0|The wall"])
        self.assertEqual(self.say(s, "another one"), ["The password is changed.", "@P|2|1|0|0|The wall"])
        t = self.call(bbs)
        for line in ("@CLIENT", "@CLIENT x", "@CLIENT 0", "@CLIENTS 1"):
            self.assertIn("A name has up to 16 letters", self.ask(t, line, "Your name: "))
        self.assertIn("@HELLO|1|", "\n".join(self.say(t, "@client 2")))

    def test_telnet_after_it(self) -> None:
        """The mode ends with the call: the next one on the channel gets text. And
        an echo that was asked for stops with the mode."""
        bbs = self.start(LOAD + ONE + "RUN\r")
        s = self.call(bbs)
        s.sendall(b"\xff\xfd\x01@CLIENT 1\r\n")
        self.assertIn("@HELLO|1|", "\n".join(self.answer(s)))
        s.sendall(b"\xff\xfd\x01")
        self.assertEqual(self.say(s, "anna"), ["@P|5|0|0|0|"])
        s.close()
        self.assertIn("There are 0 messages. Type ? for help.", self.enter(self.call(bbs), "anna"))

    def test_forum_names(self) -> None:
        """A forum whose name looks like a record starts no line of an answer, and one
        that was not read has counts of -1."""
        bbs = self.start(LOAD + '@READY FT$(1) = "@P|2|x": FT$(2) = "Two": FCNT = 2: NMAX = 0\rRUN\r')
        s = self.client(bbs)
        self.assertEqual(self.say(s, "p"), ["Forum @P|2|x is full.", "@P|2|1|0|0|@P|2|x"])
        self.assertEqual(self.say(s, "f"), ["@F|1|0|0|@P|2|x", "@F|2|-1|-1|Two", "@P|2|1|0|0|@P|2|x"])
        self.assertEqual(self.say(s, "f 2"), ["@P|2|2|0|0|Two"])


class TestStore(unittest.TestCase):
    """The store alone: lines from 60000 on, in place of the main loop, call it."""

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
        """A file of the card. test_board.py has the board's."""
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
        keys = load + settings + "@MAIN GOTO 60000\r"
        for k, line in enumerate(lines + ('PRINT "DONE"', "END")):
            keys += f"{60000 + 10 * k} {line}\r"
        with self.boot(keys + "RUN\r", load == LOAD) as bbs:
            self.assertTrue(bbs.wait(r"^DONE\nREADY\.\n", START if load == LOAD else TYPED), bbs.console)
            return bbs.console.split("\nRUN\n", 1)[1]

    def test_lost_queue(self) -> None:
        """What a caller whose connection is lost was not sent takes no room after it."""
        out = self.run_lines('UP(1) = 1: ST(1) = 1: PROCSEND(1, STRING$(200, "x")): PROCSEND(1, STRING$(200, "y"))',
                             'PRINT "before"; OT(1); LEN(OQ$(1, 1)); LEN(OQ$(1, 2))',
                             'PROCLOST(1, -54)',
                             'PRINT "after"; OT(1); LEN(OQ$(1, 1)); LEN(OQ$(1, 2))')
        self.assertRegex(out, r"(?m)^before *2 *200 *200$")
        self.assertRegex(out, r"(?m)^after *0 *0 *0$")

    def test_address(self) -> None:
        """The sysop's screen shows it. From 128.0.0.0 up it is a negative number."""
        out = self.run_lines(*(f"HEADER = {a}: PRINT FNIP$" for a in (0x0A000009, -1062731453, -1)),
                             settings="@ADDRESS A = HEADER\r")
        self.assertIn("\n10.0.0.9\n192.168.1.67\n255.255.255.255\nDONE", out)

    def test_long_idle(self) -> None:
        """An hour, whose microseconds DIV does not take."""
        out = self.run_lines("UP(1) = 1: ST(1) = 1: TL(1) = TI - 3600000000: PROCSESSIONS",
                             'PRINT: PRINT "errors"; FAIL')
        self.assertIn("\nerrors0\n", out)
        self.assertNotRegex(out, r" in \d+")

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
        """A byte a letter on the card, and an empty body."""
        self.run_lines('BN(1) = 1: BD$(1, 1) = CHR$(230) + CHR$(248) + CHR$(229)',
                       'PROCPOST(1, "S" + CHR$(216) + "REN", CHR$(197))',
                       'BN(1) = 0: PROCPOST(1, "BO", "x")')
        self.assertRegex(self.wall().decode("latin-1"),
                         rf"^@1\|1\|{self.TIME}\|SØREN\|1\|5\|Å\n æøå\n"
                         rf"@1\|2\|{self.TIME}\|BO\|0\|0\|x\n$")
        self.assertIn("#1/SØREN/Å/1/1\n[æøå]\n#2/BO/x/0/0\nDONE", self.run_lines(*self.SHOW))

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
        for name, wall, left, after in part((
                ("count too small", one.replace(b"|7|", b"|3|") + two, 2, 1),
                ("count too large", one.replace(b"|7|", b"|9|") + two, 2, 1),
                ("count past the end", one.replace(b"|7|", b"|999999999|") + two, 2, 1),
                ("count no number", one.replace(b"|7|", b"|1E9999|") + two, 1, 0),
                ("number too high", one.replace(b"@1|1|", b"@1|5001|") + two, 1, 0),
                ("text first", b"junk\n@junk\n" + b"x" * 300 + b"\n" + one + two, 2, 0),
                ("text between", one + b"\0\xff@1|\n\n" + two, 2, 1),
                ("CR LF", (one + two).replace(b"\n", b"\r\n"), 2, 1),
                ("cut in a body", one + two[:-4], 2, 2),
                ("cut in a header", one + two[:20], 1, 1))):
            with self.subTest(name):
                self.put(wall)
                out = self.run_lines(*self.SHOW, *self.POST, "M = MTOP(FM): PROCFETCH(1, M)", self.SHOW[1])
                self.assertIn(f"{self.WALL} is damaged after message {after}\n", out)
                self.assertIn(f"Messages: {left}\n", out)
                self.assertNotIn(" in ", out)
                if left == 2:
                    self.assertIn("#1/BO/one/1/1\n[first]\n#2/BO/two/1/1\n[sec", out)
                self.assertRegex(out, r"posted (\d) 0\n#\1/ANNA")
                self.assertTrue(self.wall().startswith(wall))
                self.assertIn(f"Messages: {left + 1}\n", self.run_lines())

    def test_replies(self) -> None:
        """The header of the version 2, also after a restart, and one that is
        damaged. A reply that is deleted gets a record of the version 1."""
        reply = "RE(1) = 1: " + self.POST[1] + ": RE(1) = 0"
        out = self.run_lines(*self.POST, self.POST[0], reply, *self.SHOW,
                             'PROCHEAD(2): PRINT "reply to "; HR: PROCHEAD(1): PRINT "reply to "; HR')
        self.assertIn("posted 2 0\n", out)
        self.assertIn("\n" + self.ANNA.format(2) + "DONE".join(["reply to 1\nreply to 0\n", ""]), out)
        self.assertRegex(self.wall().decode(), rf"\n@2\|2\|{self.TIME}\|ANNA\|2\|33\|1\|A \| subject\n The first")
        out = self.run_lines('PROCHEAD(2): PRINT "reply to "; HR; " "; HNO', "PROCDELETE(2)", "PROCHEAD(2): PRINT HD; HR")
        self.assertIn("\nreply to 1 2\n10\nDONE", out)
        self.assertRegex(self.wall().decode(), rf"\n@1\|2\|{self.TIME}\|ANNA\|0\|0\|\n$")
        for bad in (b"@2|1|t|BO|0|0|0|s", b"@2|1|t|BO|0|0|x|s", b"@2|1|t|BO|0|0|s", b"@3|1|t|BO|0|0|1|s",
                    b"@2|1|t|BO|0|0|1001|s", b"@12|1|t|BO|0|0|s"):
            with self.subTest(bad):
                self.put(bad + b"\n@2|2|t|BO|0|0|1|Re: s\n")
                out = self.run_lines(*self.SHOW)
                self.assertIn(f"{self.WALL} is damaged after message 0\nMessages: 1\n", out)
                self.assertIn("\n#2/BO/Re: s/0/0\nDONE", out)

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

    def test_deleted(self) -> None:
        """The record of a deleted message keeps its date and author."""
        self.put(b"@1|1|then|BO|1|3|one\n x\n@1|2|t|BO|0|0|two\n@1|3|t|BO|0|0|\n")
        show = 'PRINT "#"; HNO; "/"; HD; "/"; HT$; "/"; HA$; "/"; FAIL'
        count = 'PRINT MCNT(FM); " and "; MDEL(FM)'
        out = self.run_lines(count, "PROCDELETE(3): " + 'PRINT "#"; HNO', "PROCDELETE(1): " + show,
                             "PROCDELETE(1): " + 'PRINT "#"; HNO', "PROCHEAD(1): " + show, count)
        self.assertIn("2 and 1\n#0\n#1/0/then/BO/0\n#0\n#1/1/then/BO/0\n1 and 2\nDONE", out)
        self.assertTrue(self.wall().endswith(b"@1|1|then|BO|0|0|\n"))
        self.assertIn("1 and 2\n#2/BO/two/0/0\nDONE", self.run_lines(count, *self.SHOW))

    def test_log_lines_lost(self) -> None:
        """Only the latest 100 lines wait for the file."""
        out = self.run_lines("FOR K = 1 TO 150: PROCLOG(0, STR$(K)): NEXT K", "PROCSAVELOG(0)",
                             'DOPEN#1, LOGF$: LINE INPUT#1, A$: LINE INPUT#1, B$: PRINT A$: PRINT MID$(B$, 20)')
        self.assertRegex(out, r"\n\(51 lines are lost\)\n  -  sysop            51\nDONE")

    def test_wall_full(self) -> None:
        out = self.run_lines(*self.POST, *self.POST, settings="@SET NMAX = 1\r")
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
            load = 'IP "10.0.0.9"\r' + f.read().replace("\n", "\r") + "@SET SCRN = 0\r"
        out = self.run_lines(*self.POST, 'PROCHEAD(1): PRINT "read "; HNO; " "; FAIL', load=load)
        self.assertIn("The messages cannot be read\nPort 2323", out)
        self.assertIn("posted 0 1\n", out)
        self.assertIn("read 0 1\n", out)


class TestForums(unittest.TestCase):
    """The forums' list, and the store with more than one, called as the store is."""

    setUp = TestStore.setUp
    boot = TestStore.boot
    run_lines = TestStore.run_lines
    put = TestStore.put
    LIST, WALL, SECOND, LAST = "FORUMS.TXT", "WALL.MSG", "F02.MSG", "F08.MSG"
    USERS, SEEN = "USERS.TXT", "SEEN.TXT"
    SHOW = ('PRINT: FOR FM = 1 TO 8',
            'IF FT$(FM) <> "" THEN PRINT "*"; FM; "/"; FT$(FM); "/"; MCNT(FM); "/"; MDEL(FM); "/"; WOK(FM)',
            'NEXT FM: FM = 1')

    def put_file(self, name: str, data: bytes) -> None:
        self.put(data, "NICE/BBS/" + name)

    def get_file(self, name: str) -> bytes:
        return subprocess.run(["mtype", "-i", self.card, "::NICE/BBS/" + name],
                              check=True, capture_output=True).stdout

    def message(self, n: int, subject: str) -> bytes:
        return b"@1|%d|t|BO|0|0|%s\n" % (n, subject.encode())

    def test_no_list(self) -> None:
        """Only the wall, also where another forum has a file."""
        self.put_file(self.WALL, self.message(1, "one"))
        self.put_file(self.SECOND, self.message(1, "two"))
        for data in (None, b"", b"\n"):
            if data is not None:
                self.put_file(self.LIST, data)
            out = self.run_lines(*self.SHOW)
            self.assertIn("\n*1/The wall/1/0/1\nDONE", out)
            self.assertNotIn("damaged", out)

    def test_list(self) -> None:
        """The last line of a number counts, and no name hides the forum."""
        for data, shown in part((
                ("2|Two\n8|Eight", "1/The wall 2/Two 8/Eight"),
                ("1|Første\r\n3| A | b \r\n", "1/Første 3/A | b"),
                ("2|Two\n1|\n3|Old\n3|New\n", "2/Two 3/New"),
                ("2|Two\n2|\n", "1/The wall"),
                ("1|\n", "1/The wall"),            # one is left
                ("2|" + "x" * 30 + "\n", "1/The wall 2/" + "x" * 30))):
            with self.subTest(data):
                self.put_file(self.LIST, data.encode("latin-1"))
                out = self.run_lines(*self.SHOW)
                self.assertEqual([line.rsplit("/", 3)[0] for line in re.findall(r"^\*(.*)$", out, re.M)],
                                 re.split(r" (?=\d/)", shown), out)
                self.assertNotIn("damaged", out)

    def test_damaged_list(self) -> None:
        """The lines before and behind the damage count, and the log tells."""
        for bad in part((b"9|Nine", b"0|Zero", b"x", b"4", b"22|Two", b"5|" + b"x" * 31, b"5|\x9b2J", b"|")):
            with self.subTest(bad):
                self.put_file(self.LIST, b"2|Two\n" + bad + b"\n" + bad + b"\n3|Three\n")
                out = self.run_lines(*self.SHOW)
                self.assertEqual(out.count("damaged"), 1, out)
                self.assertIn(f"{self.LIST} is damaged in line 2\n", out)
                self.assertIn("\n*1/The wall/0/0/1\n*2/Two/0/0/1\n*3/Three/0/0/1\nDONE", out)

    def test_files(self) -> None:
        """Each forum has its own numbers, counts, and file, also after a restart."""
        self.put_file(self.LIST, b"2|Two\n8|Eight\n")
        self.put_file(self.SECOND, self.message(1, "old"))
        out = self.run_lines("BN(1) = 1", *(
            f'FM = {f}: BD$(1, 1) = "{text}": PROCPOST(1, "ANNA", "{text}"): PRINT "posted "; HNO; " "; FAIL'
            for f, text in ((1, "a"), (8, "b"), (2, "c"), (1, "d"))), "FM = 1: PROCDELETE(1)", *self.SHOW)
        self.assertIn("posted 1 0\nposted 1 0\nposted 2 0\nposted 2 0\n", out)
        shown = "\n*1/The wall/1/1/1\n*2/Two/2/0/1\n*8/Eight/1/0/1\nDONE"
        self.assertIn(shown, out)
        fetch = 'PROCFETCH(1, M): PRINT "#"; FM; "/"; HNO; "/"; HS$; "/"; BN(1); "/"; BD$(1, 1)'
        out = self.run_lines(*self.SHOW, *(f"FM = {f}: M = {m}: " + fetch for f, m in ((8, 1), (1, 2), (2, 2), (2, 3))),
                             "FM = 1", *self.SHOW[:2], "NEXT FM")
        self.assertIn(shown[:-4], out)
        self.assertIn("\n#8/1/b/1/b\n#1/2/d/1/d\n#2/2/c/1/c\n#2/0/", out)
        self.assertNotIn("damaged", out)
        self.assertEqual([self.get_file(name).count(b"ANNA") for name in (self.WALL, self.SECOND, self.LAST)], [3, 1, 1])

    def test_damaged_forum(self) -> None:
        self.put_file(self.LIST, b"2|Two\n")
        self.put_file(self.WALL, self.message(1, "one"))
        self.put_file(self.SECOND, self.message(1, "one") + b"junk\n" + self.message(2, "two"))
        out = self.run_lines(*self.SHOW)
        self.assertIn(f"{self.SECOND} is damaged after message 1\n", out)
        self.assertNotIn(self.WALL + " is", out)
        self.assertIn("\n*1/The wall/1/0/1\n*2/Two/2/0/1\nDONE", out)

    def test_failed_forum(self) -> None:
        """Only the one that failed is read again."""
        self.put_file(self.LIST, b"2|Two\n")
        self.put_file(self.WALL, self.message(1, "one"))
        self.put_file(self.SECOND, self.message(1, "two"))
        state = 'PRINT "state "; FM; " "; FAIL; " "; HNO; " "; WOK(1); " "; WOK(2); " "; HS$'
        out = self.run_lines('P$ = FPRE$: FPRE$ = "NONE/"', "FM = 2: PROCHEAD(1): " + state,
                             "FM = 1: PROCHEAD(1): " + state, "FPRE$ = P$: FM = 2: PROCHEAD(1): " + state)
        self.assertRegex(out, r"state 2 1 0 1 0 .*\n(.*\n)*state 1 0 1 1 0 one\nstate 2 0 1 1 1 two\n")

    def test_counts(self) -> None:
        """A first visit to forums of 150, 45, and 5 messages, more than 99 new,
        and a mark above the highest number."""
        self.put_file(self.LIST, b"2|Two\n3|Three\n")
        for name, n in ((self.WALL, 150), (self.SECOND, 45), (self.SECOND.replace("2", "3"), 5)):
            self.put_file(name, b"".join(self.message(k, "s") for k in range(1, n + 1)))
        out = self.run_lines('FOR F = 1 TO 3: PRINT "#"; FNMARK(1, F); " "; FNNEW(1, F); " "; FNNEXT(1, F): NEXT F',
                             'SN%(1, 1) = 1: PRINT "#"; FNMARK(1, 1); " "; FNNEW(1, 1); " "; FNNEW$(FNNEW(1, 1)); " "; FNNEXT(1, 1)',
                             'SN%(1, 1) = 51: PRINT "#"; FNNEW$(FNNEW(1, 1)); " "; FNNEXT(1, 1)',
                             'SN%(1, 2) = 900: PRINT "#"; FNMARK(1, 2); " "; FNNEW(1, 2); " "; FNNEXT(1, 2)')
        self.assertIn("\n#130 20 131\n#25 20 26\n#0 5 1\n#0 100 99+ 1\n#99+ 51\n#45 0 0\nDONE", out)

    def seen(self, *lines: str, **settings: str) -> str:
        """What is read of the marks of ANNA and BO, after the lines."""
        self.put_file(self.USERS, TestUsers.record(cast(TestUsers, TestUsers), "ANNA")
                      + TestUsers.record(cast(TestUsers, TestUsers), "BO"))
        return self.run_lines(*lines, 'FOR K = 1 TO 2: PRINT "#"; SN%(K, 1); " "; SN%(K, 2); " "; SN%(K, 3): NEXT K',
                              **settings)

    def test_seen_file(self) -> None:
        """The last record of a name counts, and a damaged one, a user who is
        gone, and an empty line are skipped."""
        self.put_file(self.SEEN, b"@1|ANNA|t|1:17,2:4\njunk\n@1|GONE|t|1:3\n@1|BO|t|1:2,9:1\n"
                      b"@1|BO|t|2:5,3:0\n\n@1|ANNA|t|1:7\r\n@1|BO|t|")
        out = self.seen()
        self.assertIn(f"\n{self.SEEN} is damaged in line 2\n", out)
        self.assertEqual(out.count("damaged"), 1, out)
        self.assertIn("\n#8 0 0\n#0 0 0\nDONE", out)
        bad = ("@1|BO|t|1:x", "@1|BO|t|1", "@1|BO|t|1:1001", "@1|BO|t|0:1", "@1|BO|t|1:-1", "@1|BO",
               "@2|BO|t|1:1", "@1|BO|t|1:1,,2:1", "@1|BO|t|:1")
        out = self.run_lines(*[f'PRINT "#"; FNSEEN("{line}")' for line in bad + ("@1|BO|t|1:1,2:1,",)])
        self.assertIn("\n#0" * len(bad) + "\n#1\nDONE", out)

    def test_seen_written(self) -> None:
        """A record for a call that moved a mark, behind a file with no LF at its
        end. A file that cannot be read gets none, and one that cannot be
        written stops no one."""
        self.put_file(self.SEEN, b"@1|BO|t|2:5")
        put = 'UR(1) = 1: SC(1) = 1: SN%(1, 1) = 4: SN%(1, 3) = 1: PROCPUTSEEN(1): PRINT "put "; FAIL; " "; SC(1)'
        out = self.seen(put, "UR(1) = 2: PROCPUTSEEN(1)")
        self.assertIn("\nput 0 0\n", out)
        self.assertRegex(self.get_file(self.SEEN).decode(), r"^@1\|BO\|t\|2:5\n@1\|ANNA\|[\d: -]+\|1:3,3:0\n$")
        before = self.get_file(self.SEEN)
        out = self.seen(put, settings='@SET BAD$ = "NONE"\r@SEEN F$ = DIR$(BAD$, SEEN$)\r')
        self.assertIn(f"\n{self.SEEN} cannot be read\n", out)
        self.assertIn("\n#4 0 1\n#0 0 0\nDONE", out)    # BO's are not read, and ANNA's are the line's
        self.assertEqual(self.get_file(self.SEEN), before)
        out = self.seen('SEEN$ = "NONE/X"', put)
        self.assertIn("\nNONE/X cannot be written\nput 1 0\n", out)
        self.assertEqual(re.findall(r"^(.*) in \d+$", out, re.M), ["File error 21, no such file"])
        self.assertEqual(self.get_file(self.SEEN), before)

    def test_add(self) -> None:
        """Behind a list with no LF at its end, and after a list that could
        not be read, which is read again first."""
        self.put_file(self.LIST, b"2|Two")
        put = 'PROCPUTFORUM(3, "Three"): PRINT "put "; FAIL'
        out = self.run_lines(put, *self.SHOW)
        self.assertIn("\nput 0\n\n*1/The wall/0/0/1\n*2/Two/0/0/1\n*3/Three/0/0/1\nDONE", out)
        self.assertEqual(self.get_file(self.LIST), b"2|Two\n3|Three\n")
        out = self.run_lines(put, "BAD$ = \"\"", put, *self.SHOW,
                             settings='@SET BAD$ = "NONE"\r@LIST F$ = DIR$(BAD$, FORUM$)\r')
        self.assertIn("\nput 1\n", out)
        self.assertIn("\nput 0\n\n*1/The wall/0/0/1\n*2/Two/0/0/1\n*3/Three/0/0/1\nDONE", out)
        self.assertEqual(self.get_file(self.LIST), b"2|Two\n3|Three\n3|Three\n")

    def test_list_fails(self) -> None:
        """Then there is only the wall, and the sysop is told."""
        self.put_file(self.LIST, b"2|Two\n")
        self.put_file(self.WALL, self.message(1, "one"))
        out = self.run_lines(*self.SHOW, settings='@FORUMS IF F$ <> "" THEN DOPEN#1, "NONE/X"\r')
        self.assertIn(f"{self.LIST} cannot be read\n", out)
        self.assertNotIn("damaged", out)
        self.assertIn("\n*1/The wall/1/0/1\nDONE", out)

    def test_memory(self) -> None:
        """What is left with all users, forums, and log lines, and with three
        callers who have just written the longest post and get one in Danish."""
        self.put_file(self.LIST, "".join(f"{n}|{'x' * 30}\n" for n in range(1, 9)).encode())
        out = self.run_lines('FOR K = 1 TO UMAX: UN$(K) = STRING$(16, "a"): UD$(K) = STRING$(19, "a"): NEXT K',
                             'FOR N = 0 TO NCH: FOR K = 1 TO BMAX: BD$(N, K) = STRING$(78, "a"): NEXT K: NEXT N',
                             'FOR K = 0 TO LGN: LG$(K) = STRING$(80, "a"): NEXT K',
                             "FOR N = 1 TO NCH: FOR K = 1 TO BMAX + 3",
                             "PROCSEND(N, STRING$(78, CHR$(248)) + NL$): NEXT K: NEXT N",
                             'PRINT "free "; FRE(0); " "; FAIL')
        free = re.search(r"^free (\d+) 0$", out, re.M)
        assert free, out
        print(f"\nfree words, with all full: {free[1]}", end="", flush=True)
        self.assertGreater(int(free[1]), 4000)


class TestUsers(unittest.TestCase):
    """The users' store alone, called as the store is."""

    setUp = TestStore.setUp
    boot = TestStore.boot
    run_lines = TestStore.run_lines
    put = TestStore.put
    FILE = "USERS.TXT"
    SALT, HASH = "A" * 32, "9" * 64
    SHOW = ('PRINT "users "; UCNT; " "; UOK',
            'IF UCNT > 0 THEN FOR K = 1 TO UCNT: PRINT "#"; UN$(K); "/"; UD$(K); "/"; UF$(K); "/"; UI(K); "/"; '
            'FNUSALT$(K); "/"; FNUHASH$(K): NEXT K')

    def put_users(self, data: bytes) -> None:
        self.put(data, "NICE/BBS/USERS.TXT")

    def users(self) -> bytes:
        return subprocess.run(["mtype", "-i", self.card, "::NICE/BBS/USERS.TXT"],
                              check=True, capture_output=True).stdout

    def record(self, name: str, state: str = "U", count: int = 300, salt: str = SALT, digest: str = HASH) -> bytes:
        return f"@1|{name}|2026-12-20 14:02:11|{state}|{count}|{salt}|{digest}\n".encode("latin-1")

    def shown(self, name: str, state: str = "U", count: int = 300) -> str:
        return f"#{name}/2026-12-20 14:02:11/{state}/{count}/{self.SALT}/{self.HASH}\n"

    def write(self, name: str, state: str = "U", count: int = 300) -> str:
        return (f'PROCPUTUSER("{name}", "2026-12-20 14:02:11", "{state}", {count}, STRING$(32, "A"), STRING$(64, "9")): '
                'PRINT "put "; UNO; " "; FAIL')

    def test_write_and_read(self) -> None:
        """New users, and a change, whose last record counts, after a restart too."""
        out = self.run_lines('IF FNUSER("") THEN PRINT "a user in an empty list"',
                             self.SHOW[0], self.write("ANNA"), self.write("BO"), self.write("ANNA", "L", 5),
                             *self.SHOW, 'PRINT "found "; FNUSER("ANNA"); FNUSER("BO"); FNUSER("ANN"); FNUSER("")')
        after = "users 2 1\n" + self.shown("ANNA", "L", 5) + self.shown("BO")
        self.assertIn("server\nusers 0 1\nput 1 0\nput 2 0\nput 1 0\n" + after + "found 1200\n", out)
        self.assertEqual(self.users(), self.record("ANNA") + self.record("BO") + self.record("ANNA", "L", 5))
        out = self.run_lines(*self.SHOW)
        self.assertIn(after, out)
        self.assertNotIn(" in ", out)

    def test_danish(self) -> None:
        self.put_users(self.record("SØREN Å"))
        out = self.run_lines('A$ = "S" + CHR$(216) + "REN " + CHR$(197)', "PRINT FNUSER(A$); UCNT",
                             'PROCPUTUSER(A$, "", "U", 1, FNUSALT$(1), FNUHASH$(1)): PRINT UNO; UCNT')
        self.assertIn("\n11\n11\n", out)
        self.assertEqual(self.users().count(b"|S\xd8REN \xc5|"), 2)

    def test_damaged(self) -> None:
        """A bad line is skipped and told, and what comes after it counts."""
        bo = self.record("BO")
        for name, line in part((("no record", b"junk\n"), ("empty", b"\n"), ("no name", self.record("")),
                           ("state", self.record("ANNA", "X")), ("no iterations", self.record("ANNA", count=0)),
                           ("short salt", self.record("ANNA", salt=self.SALT[1:])),
                           ("short hash", self.record("ANNA", digest=self.HASH[1:])),
                           ("no hex", self.record("ANNA", digest="G" + self.HASH[1:])),
                           ("a blank", self.record("ANNA", digest=self.HASH[:-1] + " ")),
                           ("long", b"@1|" + b"x" * 400 + b"\n"),
                           ("version 2", self.record("ANNA").replace(b"@1|", b"@2|x|")))):
            with self.subTest(name):
                self.put_users(line + bo)
                out = self.run_lines(*self.SHOW)
                self.assertIn(f"{self.FILE} is damaged in line 1\n", out)
                self.assertIn("users 1 1\n" + self.shown("BO"), out)
                self.assertNotRegex(out, r" in \d+\n")

    def test_no_line_end(self) -> None:
        """A whole record counts, and a cut one does not; the next one starts a line."""
        for cut, left in ((1, 1), (2, 0)):
            with self.subTest(cut):
                data = self.record("ANNA")[:-cut]
                self.put_users(data)
                out = self.run_lines('PRINT "users "; UCNT; " "; UOK', self.write("BO"))
                self.assertIn(f"users {left} 1\nput {left + 1} 0\n", out)
                self.assertEqual(self.users(), data + b"\n" + self.record("BO"))

    def test_cr_lf(self) -> None:
        """An editor on a PC may leave them."""
        self.put_users(self.record("ANNA").replace(b"\n", b"\r\n") + self.record("BO"))
        out = self.run_lines(*self.SHOW)
        self.assertIn("users 2 1\n" + self.shown("ANNA") + self.shown("BO"), out)
        self.assertNotIn("damaged", out)

    def test_full(self) -> None:
        """No more than UMAX, but a change is still taken."""
        self.put_users(b"".join(self.record(f"USER {k}") for k in range(100)))
        out = self.run_lines(self.SHOW[0], self.write("ANNA"), self.write("USER 99", "L"), "PRINT UF$(100)")
        self.assertIn(f"users 100 1\n{self.FILE} is full\nput 0 1\nput 100 0\nL\n", out)
        self.put_users(b"".join(self.record(f"USER {k}") for k in range(102)))
        out = self.run_lines(self.SHOW[0])
        self.assertIn(f"{self.FILE} has more than 100 users\n", out)
        self.assertIn("users 100 1\n", out)

    def test_fails(self) -> None:
        """A file that cannot be read, or is gone, is not an empty one, and
        the users are there again when it is back."""
        back = f'USER$ = "{self.FILE}"'
        out = self.run_lines(self.write("ANNA"), 'USER$ = "NONE/X"', self.write("BO"), self.write("BO"), back,
                             'UOK = 0: USER$ = "GONE.TXT"', self.write("BO"), back, self.write("BO"), *self.SHOW)
        self.assertEqual(re.findall("^put .*", out, re.M), ["put 1 0", "put 0 1", "put 0 1", "put 0 1", "put 2 0"])
        self.assertIn("\nThe users cannot be read\n", out)
        self.assertIn("users 2 1\n" + self.shown("ANNA") + self.shown("BO"), out)
        self.assertEqual(self.users(), self.record("ANNA") + self.record("BO"))

    def test_no_card(self) -> None:
        with open(SOURCE, encoding="ascii") as f:
            load = 'IP "10.0.0.9"\r' + f.read().replace("\n", "\r") + "@SET SCRN = 0\r"
        out = self.run_lines(self.SHOW[0], self.write("ANNA"), self.SHOW[0], load=load)
        self.assertIn("\nThe users cannot be read\n", out)
        self.assertIn("users 0 0\n", out)
        self.assertIn("put 0 1\nusers 0 0\n", out)

    def test_salt(self) -> None:
        """Of the random word."""
        out = self.run_lines(*['PRINT "salt "; FNSALT$'] * 3)
        salts = re.findall("^salt ([0-9A-F]{32})$", out, re.M)
        self.assertEqual(len(set(salts)), 3, out)
        self.assertEqual(len({salt[k:k + 8] for salt in salts for k in range(0, 32, 8)}), 12, out)


class TestHash(unittest.TestCase):
    """The hash of a password alone, called as the store is."""

    setUp = TestStore.setUp
    boot = TestStore.boot
    run_lines = TestStore.run_lines
    LINES = "@COMPILE REM\r"                # the hash as lines

    def hash(self, n: int, password: bytes, salt: bytes, count: int) -> List[str]:
        """The lines that start it, in row n. A typed line is ASCII, so the
        password comes as its codes."""
        return ['P$ = ""', *(f"P$ = P$ + CHR$({c})" for c in password),
                f'PROCHASH({n}, P$, "{salt.hex().upper()}", {count})']

    def digest(self, password: bytes, salt: bytes, count: int) -> str:
        return hashlib.pbkdf2_hmac("sha256", password, salt, count).hex().upper()

    def both(self, *lines: str) -> str:
        """The output, the same compiled and as lines."""
        outs = [self.run_lines(*lines, settings=settings) for settings in ("", self.LINES)]
        self.assertEqual(*outs)
        self.assertNotIn(" in ", outs[0])
        return outs[0].split("stops the server\n")[1]

    def test_sha256(self) -> None:
        """The examples of FIPS 180, of one and two blocks, and the empty text."""
        lines, digests = [], []
        for text in (b"", b"abc", b"abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq", b"x" * 55):
            data = text + b"\x80" + bytes(-(len(text) + 9) % 64) + struct.pack(">Q", 8 * len(text))
            lines.append("FOR K = 0 TO 7: SH%(K) = SI%(K): NEXT K")
            for k in range(0, len(data), 64):
                words = struct.unpack(">16i", data[k:k + 64])
                lines += [f"SW%({i}) = {word}" for i, word in enumerate(words)] + ["J = FNSHA(0, 0)"]
            lines.append("FOR K = 0 TO 7: PRINT HEX$(SH%(K)); : NEXT K: PRINT")
            digests.append(hashlib.sha256(text).hexdigest().upper())
        self.assertEqual(self.both(*lines).split("\n")[:4], digests)

    def test_pbkdf2(self) -> None:
        """Against Python's own, with random passwords, salts, and iterations."""
        rnd = random.Random(1)
        letters = bytes([*range(32, 127), *range(160, 256)])
        lines, digests = [], []
        for size, count in ((0, 1), (8, 1), (8, 2), (9, 7), (33, 3), (63, 2), (64, 5)):
            password, salt = bytes(rnd.choices(letters, k=size)), rnd.randbytes(16)
            lines += self.hash(1, password, salt, count)
            lines += ["DO WHILE KN(1) > 0: PROCSLICE(1): LOOP", "PRINT FNDIGEST$(1)"]
            digests.append(self.digest(password, salt, count))
        self.assertEqual(self.both(*lines).split("\n")[:len(digests)], digests)

    def test_slices(self) -> None:
        """Each row has its own hash, in slices between those of the others,
        one of which starts later."""
        salt = bytes(range(16))
        jobs = [(0, b"Bl\xe5b\xe6rgr\xf8d", 30), (1, b"password", 50), (2, b"password", 31), (3, b"Password", 25)]
        lines = [line for n, password, count in jobs[:3] for line in self.hash(n, password, salt, count)]
        lines += ["Z = 0", "DO", "K = 0: FOR N = 0 TO 3: PROCSLICE(N): K = K + KN(N): NEXT N", "IF Z = 0 THEN",
                  *self.hash(3, b"Password", salt, 25), "Z = 1: K = 1", "ENDIF", "LOOP UNTIL K = 0"]
        lines.append("FOR N = 0 TO 3: PRINT FNDIGEST$(N): NEXT N")
        self.assertEqual(self.both(*lines).split("\n")[:4],
                         [self.digest(password, salt, count) for _, password, count in jobs])

    def test_no_compile(self) -> None:
        """A NiceMon before V3.4, where COMPILE is a name, and the line a Syntax error."""
        keys = LOAD + "@COMPILE COMPILE2 FNSHA\rRUN\r"
        with self.boot(keys, True) as bbs:
            self.assertTrue(bbs.wait("^The BBS needs NiceMon V3.4 or later\nREADY", START), bbs.console)
        self.assertNotIn("Port ", bbs.console)

    def test_not_compiled(self) -> None:
        """What COMPILE does not take is told, and runs as lines."""
        out = self.run_lines(*self.hash(1, b"password", bytes(16), 1), "PRINT FNDIGEST$(1)",
                             settings='@SHA XZ$ = ""\r')
        self.assertIn("\nThe hash is slow: Can't compile\n", out)
        self.assertIn(self.digest(b"password", bytes(16), 1), out)


def main(argv: List[str]) -> None:
    global CARD
    if len(argv) < 2:
        sys.exit(__doc__)
    CARD = argv.pop(1)
    unittest.main(argv=argv)


if __name__ == "__main__":
    main(sys.argv)
