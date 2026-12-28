#!/usr/bin/env python3
"""Run src/client.bas in niceemu, and let it call through tools/bridge.py.

Usage: tests/test_client.py CARD

The client has the memory of a Nexys4DDR. What it calls is the BBS in a
niceemu of its own, or a socket of the test for what the BBS does not send.
"""

import os
import re
import shutil
import socket
import sys
import tempfile
import time
import unittest
from typing import List, Tuple

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))
from bridge import CLIENT_KEYS, NEXYS, LinkedClient  # noqa: E402
from format import listed  # noqa: E402
from places import CLIENT  # noqa: E402
import test_bbs  # noqa: E402

CARD = ""
START = 90                              # the seconds for a LOAD, which takes 3 on a quiet PC


class Calls(unittest.TestCase):
    """Starts the client, and answers its call."""

    def client(self, port: int, keys: str = CLIENT_KEYS) -> LinkedClient:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        client = LinkedClient(shutil.copy(CARD, tmp.name), ("127.0.0.1", port), NEXYS + keys)
        self.addCleanup(client.close)
        return client

    def called(self, keys: str = CLIENT_KEYS) -> Tuple[LinkedClient, socket.socket]:
        """The client, and the socket that it called."""
        server = socket.create_server(("127.0.0.1", 0))
        self.addCleanup(server.close)
        server.settimeout(0.2)
        client = self.client(server.getsockname()[1], keys)
        end = time.monotonic() + START
        while True:
            try:
                s, _ = server.accept()
                break
            except TimeoutError:
                if self.ended(client) or time.monotonic() > end:
                    self.fail("no call:\n" + "\n".join(client.screen()))
        s.settimeout(10)
        self.addCleanup(s.close)
        return client, s

    def ended(self, client: LinkedClient) -> bool:
        """Whether BASIC has its READY. again after the RUN."""
        return re.search(r"^RUN\n(.*\n)*READY\.$", client.console, re.M) is not None

    def shows(self, client: LinkedClient, pattern: str, seconds: float = 10) -> str:
        """The screen, once it shows the pattern, before the client ends."""
        end = time.monotonic() + seconds
        while True:
            over = self.ended(client) or time.monotonic() > end
            text = "\n".join(client.screen())
            self.assertNotRegex(text, r"(?m)^ .* in \d{5}$")   # an error of the program
            if re.search(pattern, text, re.M):
                return text
            self.assertFalse(over, f"no {pattern!r} in:\n{text}")
            time.sleep(0.1)

    def line(self, s: socket.socket) -> bytes:
        data = b""
        while not data.endswith(b"\r\n"):
            part = s.recv(1)
            self.assertTrue(part, data)
            data += part
        return data

    def said_hello(self, keys: str = CLIENT_KEYS) -> Tuple[LinkedClient, socket.socket]:
        """The same, once the client mode is on and the BBS has asked for the name."""
        client, s = self.called(keys)
        s.sendall(b"NICE BBS\r\n\r\nYour name: ")
        self.assertEqual(self.line(s), b"@CLIENT 1\r\n")
        s.sendall(b"\r\n@HELLO|1|V0.7|78|20|20\r\n@P|1|0|0|0|\r\n")
        self.shows(client, "^Your name:")
        return client, s


class TestClient(Calls):
    def test_client_is_as_listed(self) -> None:
        with open(CLIENT, encoding="ascii") as f:
            self.assertEqual(f.read(), listed(CARD, CLIENT), "make format writes it so")

    def test_the_bbs(self) -> None:
        """The BBS itself: register, a post, a list, a message, the forums, who
        is on, and Q; and the memory that a Nexys4DDR has left."""
        with tempfile.TemporaryDirectory() as tmp, \
                test_bbs.Bbs(shutil.copy(CARD, tmp)) as bbs:
            self.assertTrue(bbs.wait("^Port 2323, ", START), bbs.console)
            client = self.client(bbs.port, CLIENT_KEYS.replace("RUN\r", "@OVER PRINT \"FREE\"; FRE(0)\rRUN\r"))
            self.shows(client, "^Your name:", START)
            client.type("s\xf8ren\r")
            self.shows(client, r"^ There is no user S\xd8REN\..*\n(.*\n)*Register \(Y/N\):")
            client.type("y\r")
            self.shows(client, "^New password:")
            client.type(test_bbs.PASSWORD)
            text = self.shows(client, r"^New password: \*{%d}$" % len(test_bbs.PASSWORD))
            self.assertNotIn(test_bbs.PASSWORD, text)
            client.type("\r")
            self.shows(client, "^Again:")
            client.type(test_bbs.PASSWORD + "\r")
            text = self.shows(client, "^Command:", 60)
            self.assertRegex(text, r"^ NICE BBS     10\.0\.0\.2 +S\xd8REN in 1 The wall\n")
            self.assertRegex(text, r"(?m)^ Welcome, S\xd8REN\.")
            client.type("p\rbl\xe5b\xe6r | gr\xf8d\r")         # typed ahead of the answer
            self.shows(client, "^Text:")
            client.type("one\r@P|2\r.\r")
            self.shows(client, r"^ Message 1 is posted\.$")
            client.type("l\r")
            text = self.shows(client, r"^ 1 message, none of them new$")
            self.assertRegex(text, r"(?m)^ {5}NO  DATE {14}AUTHOR {12}SUBJECT\n-{80}\n"
                             r" {6}1  \d{4}-\d\d-\d\d \d\d:\d\d  S\xd8REN {13}bl\xe5b\xe6r \| gr\xf8d\n\n")
            client.type("r 1\r")
            text = self.shows(client, r"^ Message 1, by S\xd8REN, ")
            self.assertRegex(text, r"\n-{80}\n bl\xe5b\xe6r \| gr\xf8d\n\n one\n @P\|2\n\n")
            client.type("a 1\ryes\r.\rr 2\r")
            self.shows(client, r"^ Message 2, by S\xd8REN, .*, answers 1 by S\xd8REN$")
            client.type("f\r")
            self.shows(client, r"^ {6}1  The wall {31}2     0$")
            client.type("w\r")
            self.shows(client, r"^ S\xd8REN {13}\d\d:\d\d:\d\d {10}0:0\d {14}menu$")
            client.type("q\r")
            text = self.shows(client, r"^ RETURN Call again   ESC Leave$")
            self.assertRegex(text, r"(?m)^ Goodbye, S\xd8REN\.\n The BBS ended the call\.$")
            client.type("\r")               # the same channel again
            self.shows(client, "^Your name:", 20)
            client.type("\x1b")
            self.shows(client, r"^ The call is ended\.$")
            client.type("\x1b")
            self.shows(client, "^READY")
            free = re.findall(r"^FREE ?(\d+)", client.console, re.M)
            self.assertEqual(len(free), 1, client.console)
            print(free[0], "words free")
            self.assertGreater(int(free[0]), 40000)
            self.assertNotRegex(bbs.console, r" in \d+$")

    def test_text(self) -> None:
        """Records and letters split over two segments, telnet's options, and the
        control characters, of which none reaches the screen."""
        client, s = self.said_hello()
        s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        client.type("x\r")
        self.assertEqual(self.line(s), b"x\r\n")
        for part in (b"\xff\xfd\0\xff", b"\xfb\x01one \xc3",
                     b"\xb8\xc3\x85\r\n@", b"T| t\x1b[2Jw\x07o\xc2\x9b \xc2\xa7\r",
                     b"\n@T| " + b"\xc3\xa6" * 78 + b"\r\n", b"x" * 300, b"\r\n@P|2|1|3", b"|100|a|b\r\n"):
            s.sendall(part)
            time.sleep(0.1)
        text = self.shows(client, "^Command:")
        self.assertRegex(text, "(?m)^ t\\[2Jwo \xa7\n \xe6{78}\n\n")
        self.assertRegex(text, "(?m)^ one \xf8\xc5\n\n\nCommand:")
        self.assertNotIn("xxx", text)
        self.assertRegex(text, r"^ NICE BBS .* X in 1 a\|b\n\n")

    def test_line(self) -> None:
        """The line that is typed: its cursor, its most characters, and that a long
        one moves under the cursor."""
        client, s = self.said_hello()
        # Each key alone, as LinkedBbs.type may split a longer text in one
        for key in ("bl\xe5q\x7fc", "\x1b[D", "\x1b[D", "\x08x", "\x1b[H", "a", *["\x1b[C"] * 9, "z",
                    "\x1b[5~", "\x1bOP", "\x1b[15~", "\r"):
            client.type(key)
        self.assertEqual(self.line(s), "abx\xe5cz\r\n".encode())
        s.sendall(b"@P|1|0|0|0|\r\n")
        line = "".join(chr(97 + k % 26) for k in range(90))
        client.type(line)
        self.shows(client, f"^Your name: {line[78 - 67:78]}$")
        client.type("\x1b[H")
        self.shows(client, f"^Your name: {line[:68]}$")
        client.type("\r")
        self.assertEqual(self.line(s), line[:78].encode() + b"\r\n")

    def test_keys(self) -> None:
        """The codes of the keys that are no character."""
        client, s = self.said_hello(CLIENT_KEYS.replace("RUN\r", '@KEY PROCROW(1, STR$(K), 1, 0)\rRUN\r'))
        for k, key in enumerate(("[A", "[B", "[C", "[D", "[H", "[5~", "[6~", "OP", "OR"), 129):
            client.type("\x1b" + key)
            self.shows(client, f"^{k}$")
        client.type("a")
        client.type("\x1b[15~")             # F5, which is dropped, as is a code of KUP and so on
        client.type("\x81")
        time.sleep(0.5)
        self.shows(client, "^97$")

    def test_busy(self) -> None:
        """Keys during an answer, which are used after it, and ESC, which is not kept."""
        client, s = self.said_hello()
        client.type("anna\rsecret\rl\r")
        self.assertEqual(self.line(s), b"anna\r\n")
        self.shows(client, r"^ Please wait\.\.\.   ESC End the call$")
        s.settimeout(0.5)
        self.assertRaises(TimeoutError, s.recv, 1)
        s.settimeout(10)
        s.sendall(b"@P|6|0|0|0|\r\n")
        self.assertEqual(self.line(s), b"secret\r\n")
        s.sendall(b"Welcome\r\n@P|2|1|5|2|The wall\r\n")
        self.assertEqual(self.line(s), b"l\r\n")
        s.sendall(b"@M|5|2026-12-28 14:30|BO|1|half an ")
        client.type("\x1b")
        self.shows(client, r"^ The call is ended\.$")
        self.assertEqual(s.recv(100), b"")

    def test_pages(self) -> None:
        """A page that is shorter than the one before, one that is too long, and an
        answer with no page, which leaves the old one; and more remarks than rows."""
        client, s = self.said_hello()

        def ask(answer: str, shows: str) -> str:
            client.type("x\r")
            self.line(s)
            s.sendall(answer.replace("\n", "\r\n").encode())
            return self.shows(client, shows)

        date = "2026-12-28 14:30"
        text = ask("".join(f"@T| line {k}\n" for k in range(40)) + "a\nb\nc\nd\n@P|2|1|0|0|w\n", "^Command:")
        self.assertRegex(text, r"\n line 21\n-{80}\n b\n c\n d\nCommand:")
        text = ask(f"@M|12|{date}|BO|1|new\n@M|3|{date}|ANNA|0|old\n@O|2\n@P|2|1|12|1|w\n", "^     NO")
        text = self.shows(client, "^ RETURN lists older messages.$")
        self.assertRegex(text, rf"-\n  \*  12  {date}  BO {{16}}new\n"
                         rf"      3  {date}  ANNA {{14}}old\n{{20}}\n-{{80}}\n RETURN")
        text = ask("There is no message 9.\n@P|2|1|12|1|w\n", "^ There is no message 9.$")
        self.assertRegex(text, r"(?m)^  \*  12 .*\n      3 .*old$")
        text = ask("@P|2|1|12|100|w\n", "^ 12 messages, more than 99 of them new$")
        ask("@F|1|-1|-1|gone\n@F|2|7|100|full\n@P|2|1|-1|-1|w\n", r"^ The messages cannot be read now\.$")
        self.shows(client, r"^      1  gone {35}-     -\n      2  full {35}7   >99\n\n")

    def test_damaged(self) -> None:
        """Records that are dropped, and the client goes on."""
        client, s = self.said_hello()
        client.type("x\r")
        self.line(s)
        for bad in ("@", "@M", "@X|1", "@M|1|2|3", "@M|x|d|a|1|bad", "@M|0|d|a|1|bad", "@M|1|d|a|2|bad",
                    "@F|1E9|1|1|bad", "@F||1|1|bad", "@F|9E9999|1|1|bad", "@O|", "@R|1|d|a|-1||bad", "@W|bad",
                    "@P", "@P|9|1|1|1|bad", "@P|2|10|1|1|bad"):
            s.sendall(bad.encode() + b"\r\n")
        s.sendall(b"@T| good\r\n@P|2|1|1|1|w\r\n")
        text = self.shows(client, "^Command:")
        self.assertRegex(text, r"^ NICE BBS .* X in 1 w\n\n\n-{80}\n good\n{22}-{80}\n 1 message, 1 of them new\n")

    def test_ends(self) -> None:
        """A BBS that closes the call right after its last lines, all of which
        are read first; and what it said before a @HELLO, as when it is full."""
        client, s = self.called()
        text = b"line\r\n" * 1000 + b"The board is full\r\n"
        s.sendall(text)
        s.close()
        # A look at the screen pauses the client, so none before it has the text
        c, end = client.peer.conns[-1], time.monotonic() + 30
        while c.snd_una - c.iss <= len(text) and time.monotonic() < end:
            time.sleep(0.02)
        self.shows(client, r"^ line\n The board is full\n The BBS ended the call\.\n\n RETURN Call again")

    def test_old_bbs(self) -> None:
        """A BBS of V0.6, which takes @CLIENT 1 for a name."""
        client, s = self.called()
        s.sendall(b"\xff\xfb\x01NICE BBS V0.6\r\n\r\nYour name: ")
        self.assertEqual(self.line(s), b"@CLIENT 1\r\n")
        s.sendall(b"A name has up to 16 letters, digits, blanks, and . - _ '\r\nYour name: ")
        self.shows(client, r"^ This BBS is too old for the client, which needs V0\.7\.$")
        self.assertEqual(s.recv(100), b"")

    def test_speed(self) -> None:
        """A page of Danish letters takes no longer than one of others."""
        client, s = self.said_hello()
        took = {}
        for name, letter in (("ASCII", "x"), ("Danish", "\xe6")):
            client.type("x\r")
            self.line(s)
            start = time.monotonic()
            s.sendall((f"@T| {letter * 78}\r\n" * 20 + "@P|1|0|0|0|\r\n").encode())
            client.type("y\r")              # sent once the page is there
            self.line(s)
            took[name] = time.monotonic() - start
            s.sendall(b"@P|1|0|0|0|\r\n")
        print(f"{took['ASCII']:.2f} s for ASCII, {took['Danish']:.2f} s for Danish letters")
        self.assertLess(took["Danish"], 0.5)

    def test_no_bbs(self) -> None:
        with socket.create_server(("127.0.0.1", 0)) as server:
            port = server.getsockname()[1]
        client = self.client(port)          # no one listens there any more
        self.shows(client, r"^ No BBS answers at 10\.0\.0\.2, port 2323\.$", START)
        client.type("\x1b")
        self.shows(client, "^READY")


def main(argv: List[str]) -> None:
    global CARD
    if len(argv) < 2:
        sys.exit(__doc__)
    CARD = argv.pop(1)
    unittest.main(argv=argv)


if __name__ == "__main__":
    main(sys.argv)
