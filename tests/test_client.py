#!/usr/bin/env python3
"""Run src/client.bas in niceemu, and let it call through tools/bridge.py.

Usage: tests/test_client.py CARD

The client has the memory of a Nexys4DDR. What it calls is the BBS in a
niceemu of its own, or a socket of the test for what the BBS does not send.
"""

import os
import random
import re
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import time
import unittest
from typing import List, Tuple

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))
from bridge import CLIENT_KEYS, CLIENT_LOAD, NEXYS, PAUSE, ROM, ROM32, SCREEN, SSHBIN, LinkedClient  # noqa: E402
from format import listed  # noqa: E402
from places import CLIENT  # noqa: E402
import test_bbs  # noqa: E402

CARD = ""
START = 90                              # the seconds for a LOAD, which takes 3 on a quiet PC


class Calls(unittest.TestCase):
    """Starts the client, and answers its call."""

    BOOK = "::NICE/BBS/PHONE.TXT"

    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = tmp.name
        self.card = shutil.copy(CARD, tmp.name)

    def client(self, port: int, keys: str = CLIENT_KEYS, card: bool = True, memory: str = NEXYS,
               rom: str = ROM) -> LinkedClient:
        client = LinkedClient(self.card if card else "", ("127.0.0.1", port), memory + keys, rom=rom)
        self.addCleanup(client.close)
        return client

    def put_book(self, text: str) -> None:
        path = os.path.join(self.tmp, "book")
        with open(path, "wb") as f:
            f.write(text.encode("latin-1"))
        subprocess.run(["mcopy", "-o", "-i", self.card, path, self.BOOK], check=True)

    def book(self) -> str:
        """The phone book's file, or "" with none."""
        return subprocess.run(["mtype", "-i", self.card, self.BOOK], capture_output=True).stdout.decode("latin-1")

    def called(self, keys: str = CLIENT_KEYS) -> Tuple[LinkedClient, socket.socket]:
        """The client, and the socket that it called."""
        self.server = server = socket.create_server(("127.0.0.1", 0))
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
        self.hello(client, s)
        return client, s

    def hello(self, client: LinkedClient, s: socket.socket) -> None:
        s.sendall(b"NICE BBS\r\n\r\nYour name: ")
        self.assertEqual(self.line(s), b"@CLIENT 1\r\n")
        s.sendall(b"\r\n@HELLO|1|V0.7|78|20|20\r\n@P|1|0|0|0|\r\n")
        self.shows(client, "^Your name:")

    def at_menu(self, *rows: str, end: str = "@P|2|1|12|0|w") -> Tuple[LinkedClient, socket.socket]:
        """The same, logged in, with these rows in the list that the client asks for by itself."""
        client, s = self.said_hello()
        self.log_in(client, s, *rows, end=end)
        return client, s

    def log_in(self, client: LinkedClient, s: socket.socket, *rows: str, end: str = "@P|2|1|12|0|w") -> None:
        client.type("x\r")
        self.answer(s, "X", end)
        self.answer(s, "L", *rows, end)
        self.shows(client, "^ RETURN Read ")

    def answer(self, s: socket.socket, line: str, *answer: str) -> None:
        """The client sends this line, and gets this answer."""
        self.assertEqual(self.line(s), line.encode() + b"\r\n")
        s.sendall("".join(a + "\r\n" for a in answer).encode())


DATE = "2026-12-28 14:30"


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
            self.colors(client)
            client.type("y")
            self.shows(client, "^New password:")
            client.type(test_bbs.PASSWORD)
            text = self.shows(client, r"^New password: \*{%d}$" % len(test_bbs.PASSWORD))
            self.assertNotIn(test_bbs.PASSWORD, text)
            client.type("\r")
            self.shows(client, "^Again:")
            client.type(test_bbs.PASSWORD + "\r")
            text = self.shows(client, r"^ There are no messages yet\.(.*\n)+ RETURN Read", 60)
            self.assertRegex(text, r"^ NICE BBS     10\.0\.0\.2 +S\xd8REN in 1 The wall\n")
            self.assertRegex(text, r"(?m)^ Welcome, S\xd8REN\.")
            client.type("pbl\xe5b\xe6r | gr\xf8d\r")
            client.type("one\r@P|2\r.\r/A\r\r\xe6nd\r")
            text = self.shows(client, "^ 6 \xe6nd$")
            self.assertRegex(text, r"\n A new message in 1 The wall\n-{80}\n Subject: bl\xe5b\xe6r \| gr\xf8d\n\n"
                             r" 1 one\n 2 @P\|2\n 3 \.\n 4 /A\n 5\n 6 \xe6nd\n 7\n")
            self.colors(client)
            client.type("\x1bOP")
            self.shows(client, r"^ Message 1 is posted\.$")
            text = self.shows(client, r"^ RETURN Read")
            self.colors(client)
            self.assertRegex(text, r"(?m)^ {5}NO  DATE {14}AUTHOR {12}SUBJECT\n-{80}\n"
                             r"> {5}1  \d{4}-\d\d-\d\d \d\d:\d\d  S\xd8REN {13}bl\xe5b\xe6r \| gr\xf8d\n\n")
            client.type("\r")
            text = self.shows(client, r"^ Message 1, by S\xd8REN, ")
            self.assertRegex(text, r"\n-{80}\n bl\xe5b\xe6r \| gr\xf8d\n\n one\n @P\|2\n \.\n /A\n\n \xe6nd\n\n")
            client.type("a")
            self.shows(client, r"^ Answer to message 1, by S\xd8REN\n-+\n Subject: Re: bl\xe5b\xe6r \| gr\xf8d$")
            client.type("yes")
            client.type("\x1bOP")
            self.shows(client, r"^ Message 2 is posted\.(.*\n)+ RETURN Read")
            client.type("\r")
            self.shows(client, r"^ Message 2, by S\xd8REN, .*, answers 1 by S\xd8REN$")
            client.type("\x1b")
            self.shows(client, "^> {5}2 .*\n {6}1 ")
            client.type("\x1b")
            self.shows(client, r"^> {5}1  The wall {31}2     0$")
            client.type("w")
            self.shows(client, r"^ S\xd8REN {13}\d\d:\d\d:\d\d {10}0:0\d {14}menu$")
            for shows in ("^ RETURN Read", "^ RETURN Open"):    # the list, the forums, and out
                client.type("\x1b")
                self.shows(client, shows)
            client.type("\x1b")
            text = self.shows(client, r"^ RETURN Call   N New ")
            self.assertRegex(text, r"(?m)^ Goodbye, S\xd8REN\.\n The BBS ended the call\.$")
            client.type("\x1b")
            self.shows(client, "^READY")
            free = re.findall(r"FREE ?(\d+)", client.console)   # the link may leave a #0E before it
            self.assertEqual(len(free), 1, client.console)
            print(free[0], "words free")
            self.assertGreater(int(free[0]), 30000)
            self.assertNotRegex(bbs.console, r" in \d+$")

    def colors(self, client: LinkedClient) -> None:
        """Every shade has little blue, and the cursor of BASIC is off."""
        client.link.control(PAUSE)
        words, cursor = client.link.read(SCREEN, 32 * 80), client.link.read_word(0xFFFFFF80)
        client.link.control(0)
        for word in {w >> 8 for w in words}:
            for red, green, blue in ((word >> k + 8 & 15, word >> k + 4 & 15, word >> k & 15) for k in (0, 12)):
                self.assertLessEqual(blue, 9)
                self.assertLessEqual(blue, max(red, green))
        self.assertEqual({w >> 20 for w in words[:80]}, {0x061})    # the first row is green
        self.assertEqual({w >> 20 for w in words[-80:]}, {0x061})
        self.assertEqual(cursor & 0x40, 0)

    def test_text(self) -> None:
        """Records and letters split over two segments, telnet's options, and the
        control characters, of which none reaches the screen."""
        client, s = self.at_menu()
        s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        client.type("w")
        self.assertEqual(self.line(s), b"W\r\n")
        for part in (b"\xff\xfd\0\xff", b"\xfb\x01one \xc3",
                     b"\xb8\xc3\x85\r\n@", b"T| t\x1b[2Jw\x07o\xc2\x9b \xc2\xa7\r",
                     b"\n@T| " + b"\xc3\xa6" * 78 + b"\r\n", b"x" * 300, b"\r\n@P|2|1|3", b"|100|a|b\r\n"):
            s.sendall(part)
            time.sleep(0.1)
        text = self.shows(client, r"^ NICE BBS .* X in 1 a\|b\n\n")
        self.assertRegex(text, "(?m)^ t\\[2Jwo \xa7\n \xe6{78}\n\n")
        self.assertRegex(text, "(?m)^ one \xf8\xc5\n\n\n\n W Look again")
        self.assertNotIn("xxx", text)

    def test_line(self) -> None:
        """The line that is typed: its cursor, its most characters, and that a long
        one moves under the cursor."""
        client, s = self.said_hello()
        # Each key alone, as LinkedBbs.type may split a longer text in one
        for key in ("bl\xe5q\x7fc", "\x1b[D", "\x1b[D", "\x08x", "\x1b[H", "a", *["\x1b[C"] * 9, "z",
                    "\x1b[5~", "\x1bOP", "\x1b[15~", "\r"):
            client.type(key)
        self.assertEqual(self.line(s), "ABX\xc5CZ\r\n".encode())
        s.sendall(b"@P|3|1|0|0|w\r\n")
        self.shows(client, "^Subject:")
        line = "".join(chr(97 + k % 26) for k in range(90))
        client.type(line)
        self.shows(client, f"^Subject: {line[78 - 69:78]}$")
        client.type("\x1b[H")
        self.shows(client, f"^Subject: {line[:70]}$")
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
        """Keys during an answer, which are used after it, and ESC, which ends the
        call once the user was told to wait, and is a key as the others before."""
        client, s = self.said_hello()
        client.type("anna\rsecret\rw")
        self.assertEqual(self.line(s), b"ANNA\r\n")
        wait = r"^ Please wait\.\.\.   ESC End the call$"
        self.shows(client, wait)
        s.settimeout(0.5)
        self.assertRaises(TimeoutError, s.recv, 1)
        s.settimeout(10)
        s.sendall(b"@P|6|0|0|0|\r\n")
        self.answer(s, "secret", "Welcome", "@P|2|1|5|2|The wall")
        self.answer(s, "L", "@P|2|1|5|2|The wall")
        self.answer(s, "W", f"@W|{DATE}|0:00|0:00|half", "@W|half a rec")
        self.shows(client, wait)
        client.type("\x1b\x1bn")           # what comes before the end is seen is dropped
        self.shows(client, r"^ The call is ended\.\n(.*\n)* RETURN Call")
        self.assertEqual(s.recv(100), b"")

    def test_pages(self) -> None:
        """A page that is shorter than the one before, one that is too long, and an
        answer with no page, which leaves the old one; and more remarks than rows."""
        client, s = self.at_menu()
        client.type("w")
        self.answer(s, "W", *(f"@T| line {k}" for k in range(40)), "a", "b", "c", "d", "@P|2|1|0|0|w")
        text = self.shows(client, "^ d$")
        self.assertRegex(text, r"\n line 21\n-{80}\n b\n c\n d\n\n")
        client.type("\x1b")
        self.answer(s, "L", f"@M|12|{DATE}|BO|1|new", f"@M|3|{DATE}|ANNA|0|old", "@O|2", "@P|2|1|12|1|w")
        text = self.shows(client, r"^ 12 messages, 1 of them new\. More below\.$")
        self.assertRegex(text, rf"-\n> \*  12  {DATE}  BO {{16}}new\n"
                         rf"      3  {DATE}  ANNA {{14}}old\n{{20}}\n-{{80}}\n 12")
        client.type("\r")
        self.answer(s, "R 12", "There is no message 12.", "@P|2|1|12|1|w")
        text = self.shows(client, "^ There is no message 12.$")
        self.assertRegex(text, r"(?m)^> \*  12 .*\n      3 .*old$")
        client.type("f")
        self.answer(s, "F", "@F|1|-1|-1|gone", "@F|2|7|100|full", "@P|2|2|-1|-1|w")
        self.shows(client, r"^ The messages cannot be read now\.$")
        self.shows(client, r"^      1  gone {35}-     -\n>     2  full {35}7   >99\n\n")

    def test_list(self) -> None:
        """The bar in a list of three pages, over their ends and with the page keys;
        the way back from a message; and the others of the list from there."""
        def page(*numbers: int, older: int) -> List[str]:
            return [*(f"@M|{k}|{DATE}|BO|0|s{k}" for k in numbers), f"@O|{older}", "@P|2|1|12|0|w"]

        up, down = "\x1b[A", "\x1b[B"
        client, s = self.at_menu(*page(9, 8, older=6))
        client.type(up)                     # the first message, so nothing comes
        client.type(down)
        self.shows(client, "^      9 .*\n>     8 ")
        client.type(down)
        self.answer(s, "L 6", *page(6, 5, older=3))
        self.shows(client, "^>     6 .*\n      5 .*\n\n")
        client.type("\x1b[6~")
        self.answer(s, "L 3", *page(3, 1, older=0))
        self.shows(client, "^>     3 (.*\n)* 12 messages, none of them new$")
        client.type("\x1b[6~")              # no older ones
        client.type(up)
        self.answer(s, "L 6", *page(6, 5, older=3))
        self.shows(client, "^      6 .*\n>     5 ")
        client.type(up)
        self.shows(client, "^>     6 .*\n      5 ")
        client.type("\r")
        self.answer(s, "R 6", f"@R|6|{DATE}|BO|0||s6", "@T| text", "@P|2|1|12|0|w")
        self.shows(client, "^ Message 6, .*\n-+\n s6\n\n text\n\n")
        client.type(up)                     # the first of its page
        client.type(down)
        self.answer(s, "R 5", f"@R|5|{DATE}|BO|0||s5", "@P|2|1|12|0|w")
        self.shows(client, "^ Message 5, ")
        client.type("a")
        self.shows(client, "^ Answer to message 5, by BO\n-+\n Subject: Re: s5$")
        client.type("\x1b")                 # nothing is written, so it asks nothing
        self.answer(s, "L 6", *page(6, 5, older=3))
        self.shows(client, "^      6 .*\n>     5 ")
        client.type("\x1b[5~")
        self.answer(s, "L", *page(9, 8, older=6))
        self.shows(client, "^      9 .*\n>     8 ")
        client.type(up)
        client.type(down)
        client.type("\r")
        self.answer(s, "R 8", f"@R|8|{DATE}|BO|0||s8", "@P|2|1|12|0|w")
        self.shows(client, "^ Message 8, ")
        client.type("\x1b")
        self.answer(s, "L", *page(9, 8, older=6))
        self.shows(client, "^      9 .*\n>     8 ")
        client.type("\x1b[5~")              # the first page
        client.type("m")
        self.answer(s, "N *", "All messages in w are marked as seen.", "@P|2|1|12|0|w")
        self.answer(s, "L", *page(9, 8, older=6))
        self.shows(client, "^ All messages in w are marked as seen\\.$")

    def test_other_forum(self) -> None:
        """N, which goes on in another forum, whose list ESC goes back to; the forum
        that RETURN opens; and one that the sysop hides while its list comes."""
        client, s = self.at_menu(f"@M|9|{DATE}|BO|0|nine", "@O|0")
        client.type("n")
        self.answer(s, "N", "There are no new messages in w. On to 2 v.",
                    "", f"@R|3|{DATE}|BO|0||three", "@P|2|2|3|0|v")
        self.shows(client, r"^ NICE BBS .* X in 2 v\n(.*\n)* There are no new messages in w\. On to 2 v\.$")
        client.type("\x1b[A")               # no list of this forum yet
        client.type("n")
        self.answer(s, "N", "There are no new messages.", "@P|2|2|3|0|v")
        self.shows(client, r"^ Message 3, (.*\n)* There are no new messages\.$")
        client.type("\x1b")
        self.answer(s, "L", f"@M|3|{DATE}|BO|0|three", "@O|0", "@P|2|2|3|0|v")
        self.shows(client, "^>     3 ")
        client.type("\x1b")
        self.answer(s, "F", "@F|1|9|0|w", "@F|2|3|0|v", "@P|2|2|3|0|v")
        self.shows(client, "^      1  w .*\n>     2  v ")
        client.type("\x1b[A")
        client.type("\r")
        self.answer(s, "F 1", "@P|2|1|9|0|w")
        hidden = "The sysop has hidden this forum. You are in v now."
        self.answer(s, "L", f"@M|9|{DATE}|BO|0|nine", "@O|0", hidden, "@P|2|2|3|0|v")
        self.answer(s, "L", f"@M|3|{DATE}|BO|0|three", "@O|0", "@P|2|2|3|0|v")
        self.shows(client, r"^ NICE BBS .* X in 2 v\n(.*\n)*>     3 (.*\n)* The sysop has hidden this forum\.")
        client.type("\x1b")
        self.answer(s, "F", "@F|2|3|0|v", "@P|2|2|3|0|v")
        client.type("\x1b")
        self.answer(s, "Q", "Goodbye, X.")
        s.close()
        self.shows(client, r"^ Goodbye, X\.\n The BBS ended the call\.$")

    def test_damaged(self) -> None:
        """Records that are dropped, and the client goes on."""
        client, s = self.at_menu()
        client.type("w")
        self.answer(s, "W", "@", "@M", "@X|1", "@M|1|2|3", "@M|x|d|a|1|bad", "@M|0|d|a|1|bad", "@M|1|d|a|2|bad",
                    "@F|1E9|1|1|bad", "@F||1|1|bad", "@F|9E9999|1|1|bad", "@O|", "@R|1|d|a|-1||bad", "@W|bad",
                    "@P", "@P|9|1|1|1|bad", "@P|2|10|1|1|bad", "@T| good", "@P|2|1|1|1|v")
        text = self.shows(client, "^ NICE BBS .* X in 1 v\n")
        self.assertRegex(text, r"^.*\n\n\n-{80}\n good\n{22}-{80}\n 1 message, 1 of them new\n")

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
        self.shows(client, r"^ line\n The board is full\n The BBS ended the call\.\n\n RETURN Call ")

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


class TestEditor(Calls):
    """The editor, and a message on its way to the BBS."""

    F1 = "\x1bOP"
    UP, DOWN, RIGHT, LEFT, HOME = ("\x1b[" + k for k in "ABCDH")

    def keys(self, client: LinkedClient, *keys: str) -> None:
        """Each alone, as LinkedBbs.type may split a longer text in a key."""
        for key in keys:
            client.type(key)

    def lines(self, client: LinkedClient, *lines: str) -> str:
        """Waits for these lines on the page, and none behind them."""
        text = "".join(re.escape(f"{k:2} {line}".rstrip()) + r"\n" for k, line in enumerate(lines, 1))
        return self.shows(client, "^" + text + (f"{len(lines) + 1:2}\\n" if len(lines) < 20 else "-"))

    def test_keys(self) -> None:
        """The cursor over the ends of lines, RETURN and DEL in them, and words
        that go to the next line."""
        client, s = self.at_menu()
        client.type("pHello\rone two")
        self.keys(client, *[self.LEFT] * 3, "\r")
        self.lines(client, "one", "two")
        self.keys(client, "\x7f")
        self.lines(client, "one two")
        self.keys(client, self.HOME, "\x7f", "X", self.LEFT, self.LEFT, "!")    # LEFT goes to the subject
        self.shows(client, "^ Subject: Hello!$")
        self.keys(client, self.RIGHT, "Y", self.DOWN, "Z", self.UP, self.UP, self.UP, "?")
        self.lines(client, "YXone two", "Z")
        self.shows(client, r"^ Subject: H\?ello!$")
        self.keys(client, self.DOWN, self.DOWN, self.DOWN, "a" * 70 + " ", "bbbb c")
        self.lines(client, "YXone two", "Z", "a" * 70 + " bbbb", "c")
        self.keys(client, self.UP, self.HOME, "d ")
        self.lines(client, "YXone two", "Z", "d " + "a" * 70, "bbbb c")
        self.keys(client, self.DOWN, self.HOME, "e" * 60 + "\r")
        self.keys(client, self.UP, self.HOME, "f" * 20)      # a long word takes 16 more
        self.lines(client, "YXone two", "Z", "d " + "a" * 70, "f" * 16 + "e" * 60, "bbbb c")
        self.keys(client, *[self.RIGHT] * 60, "ghi")        # but goes on behind its end
        self.lines(client, "YXone two", "Z", "d " + "a" * 70, "f" * 16 + "e" * 60, "ghi", "bbbb c")
        self.keys(client, self.DOWN, "k" * 60 + " ", self.UP, "j" * 9 + " ", "l" * 66)   # no room below
        self.lines(client, "YXone two", "Z", "d " + "a" * 70, "f" * 16 + "e" * 60, "ghi" + "j" * 9, "l" * 66,
                   "bbb" + "k" * 60 + " b c")

    def test_full(self) -> None:
        """The last line, a word that finds no line, and the most of a subject."""
        client, s = self.at_menu()
        client.type("p" + "s" * 75 + "\r")
        client.type("\r".join(str(k) for k in range(1, 21)) + "\r")
        text = self.shows(client, r"^ A message has up to 20 lines\.$")
        self.assertRegex(text, r"\n Subject: s{70}\n\n 1 1\n(.*\n)*20 20\n-")
        client.type("x" * 80)
        self.lines(client, *(str(k) for k in range(1, 20)), "20" + "x" * 74)
        self.keys(client, self.UP, "\r")
        text = self.lines(client, *(str(k) for k in range(1, 20)), "20" + "x" * 74)
        client.type(self.F1)
        self.answer(s, "P", "@P|3|1|0|0|w")
        self.answer(s, "s" * 70, "@P|4|1|0|0|w")
        for k in range(1, 20):
            self.assertEqual(self.line(s), f" {k}\r\n".encode())
        self.assertEqual(self.line(s), b" 20" + b"x" * 74 + b"\r\n")
        self.answer(s, ".", "Message 1 is posted.", "@P|2|1|1|0|w")
        self.assertEqual(self.line(s), b"L\r\n")

    def test_refused(self) -> None:
        """Nothing is sent without a subject and a text. A message that the BBS does
        not take, or cannot save, is in the editor again; and ESC, which asks."""
        client, s = self.at_menu()
        client.type("p")
        client.type(self.F1)
        self.shows(client, r"^ The message needs a subject\.$")
        client.type("sub")
        client.type(self.F1)
        self.shows(client, r"^ The message has no text\.$")
        client.type("text")
        client.type(self.F1)
        self.answer(s, "P", "You may post 10 messages in an hour.", "@P|2|1|0|0|w")
        text = self.shows(client, r"^ You may post 10 messages in an hour\.$")
        self.assertRegex(text, r"\n Subject: sub\n\n 1 text\n(.*\n)* F1 Send ")
        client.type(self.F1)
        self.answer(s, "P", "@P|3|1|0|0|w")
        self.answer(s, "sub", "@P|4|1|0|0|w")
        self.assertEqual(self.line(s), b" text\r\n")
        self.answer(s, ".", "The message cannot be saved now.", "@P|4|1|0|0|w")
        self.answer(s, "/A", "The message is dropped.", "@P|2|1|0|0|w")
        text = self.shows(client, r"^ The message cannot be saved now\.$")
        self.assertNotIn("dropped", text)
        self.assertRegex(text, r"\n Subject: sub\n\n 1 text\n(.*\n)* F1 Send ")
        client.type("\x1b")
        self.shows(client, r"^ Drop this message\?$")
        client.type("n!")
        self.lines(client, "text!")
        client.type("\x1b")
        self.shows(client, r"^ Drop this message\?$")
        client.type("y")
        self.answer(s, "L", "@P|2|1|0|0|w")
        self.shows(client, "^ RETURN Read")
        client.type("p")                    # a new one, which is empty
        self.shows(client, "^ Subject:\n\n 1\n")

    def test_kept(self) -> None:
        """An answer is kept when the call ends, while it is written and with its end
        on the way, and goes to its forum after the next login."""
        client, s = self.at_menu(f"@M|9|{DATE}|BO|0|nine", "@O|0")
        client.type("abl\xe5")
        self.lines(client, "bl\xe5")
        s.sendall(b"You were idle for too long. Goodbye.\r\n")
        s.close()
        self.shows(client, r"^ The BBS ended the call\.\n Your message is kept\. ")
        client.type("\x1b")
        self.shows(client, r"^ Your message is not posted\. Leave and lose it\?$")
        client.type("n")
        self.shows(client, "^ RETURN Call")
        client.type("nw\r10.0.0.2\r\x7fn\r\r\r")
        self.shows(client, "^> w ")
        for again in (True, False):
            client.type("\r")
            s, _ = self.server.accept()
            s.settimeout(10)
            if again:
                self.hello(client, s)
                self.log_in(client, s, end="@P|2|2|0|0|v")
            else:                           # the entry has the name now
                s.sendall(b"Your name: ")
                self.answer(s, "@CLIENT 1", "@HELLO|1|V0.7|78|20|20", "@P|1|0|0|0|")
                self.answer(s, "X", "@P|2|2|0|0|v")
                self.answer(s, "L", "@P|2|2|0|0|v")
                self.shows(client, "^ RETURN Read")
            client.type("p")
            self.shows(client, "^ Answer to message 9, by BO\n(.*\n)* This message is not posted yet")
            self.lines(client, "bl\xe5")
            client.type(self.F1)
            self.answer(s, "F 1", "@P|2|1|9|0|w")
            self.answer(s, "A 9", "Answer to message 9: Re: nine", "@P|4|1|9|0|w")
            self.assertEqual(self.line(s), " bl\xe5\r\n".encode())
            if again:
                self.assertEqual(self.line(s), b".\r\n")
                s.close()
                self.shows(client, "^ Your message is kept, but it may be posted")
            else:
                self.answer(s, ".", "Message 10 is posted.", "@P|2|1|10|0|w")
                self.answer(s, "L", f"@M|10|{DATE}|X|0|Re: nine", "@O|0", "@P|2|1|10|0|w")
                self.shows(client, r"^>    10 (.*\n)* Message 10 is posted\.$")


class TestHostileBbs(Calls):
    """A BBS that is damaged, or means harm, or is gone."""

    def record(self, rnd: random.Random) -> bytes:
        """A line, a record in most cases, some of whose fields are wrong."""
        def number() -> str:
            return rnd.choice(["0", "1", "2", "9", "17", "100", "999999", "-1", "1E9",
                               "", "x", "99999999999", "01", "1.5"])

        def text() -> str:
            return rnd.choice(["", "ANNA", "a|b", "@P|2|1|1|1|w", "\xe6" * 78, "x" * rnd.randrange(300),
                               "\0\x1b[2J\r\x07", DATE, "|" * 9])

        kind = rnd.choice("MMMFFWRTTOPX")
        fields = {"M": [number, text, text, number, text], "F": [number, number, number, text], "O": [number],
                  "R": [number, text, text, number, text, text], "T": [text], "W": [text] * 4, "X": [text],
                  "P": [lambda: str(rnd.randrange(10)), number, number, number, text]}[kind]
        line = "|".join(["@" + kind, *(f() for f in fields)])
        if rnd.random() < 0.1:
            line = rnd.choice([line[:rnd.randrange(len(line) + 1)], text(), "@HELLO|1|", "Your name: ", line * 4])
        data = line.encode()
        if rnd.random() < 0.05:
            data += bytes(rnd.randrange(256) for _ in range(20))
        return data + rnd.choice([b"\r\n"] * 9 + [b"\n"])

    def redial(self, client: LinkedClient) -> socket.socket:
        """The next call. The phone book may have had a random key already."""
        keys = {"RETURN Call": "\r", "N Stay": "n", "N Keep": "n", "UP Back": "\x1b", "ESC End": ""}
        for _ in range(10):
            text = self.shows(client, "^ .*(" + "|".join(keys) + ").*$")
            client.type(next(key for shown, key in keys.items() if shown in text.split("\n")[-1]))
            self.server.settimeout(1)
            try:
                s, _ = self.server.accept()
                return s
            except TimeoutError:
                pass
        self.fail("no call:\n" + text)

    def test_junk(self) -> None:
        """Answers of random records to random keys. No error of the program comes,
        its memory stays, and the next call is as any other."""
        rnd = random.Random(int(os.environ.get("SEED", "1")))
        self.put_book("w|10.0.0.2|2323|X\n")
        client, s = self.called(CLIENT_KEYS.replace("RUN\r", '@OVER PRINT "FREE"; FRE(0)\rRUN\r'))
        s.settimeout(0.05)
        calls = 1
        s.sendall(b"Your name: @HELLO|1|\r\n")
        s.sendall(b"\r\n@HELLO|1|V0.7|78|20|20\r\n@P|1|0|0|0|\r\n")
        end = time.monotonic() + 25
        while time.monotonic() < end:
            gone = False
            try:
                s.sendall(b"".join(self.record(rnd) for _ in range(rnd.randrange(12)))
                          + b"@P|%d|1|5|1|w\r\n" % rnd.choice([1, 2, 2, 2, 2, 2, 2, 3, 4, 5, 6, 7, 8]))
                client.type(rnd.choice(["\r", "\r", "\r", "n", "l", "f", "w", "m", "a", "p", "c", "y", "abc",
                                        "\x1b", "\x7f",
                                        "\x1b[A", "\x1b[B", "\x1b[5~", "\x1b[6~", "\x1bOP"]))
                while s.recv(65536):
                    pass
                gone = True
            except TimeoutError:
                pass
            except OSError:
                gone = True
            if gone:                        # ESC, so the client is in its phone book
                s.close()
                s = self.redial(client)
                s.settimeout(0.05)
                s.sendall(b"Your name: ")
                s.sendall(b"\r\n@HELLO|1|V0.7|78|20|20\r\n@P|1|0|0|0|\r\n")
                calls += 1
        s.close()
        self.shows(client, "^ .*(RETURN Call|N Stay|N Keep|UP Back)", 30)
        s = self.redial(client)
        s.settimeout(10)
        s.sendall(b"Your name: ")
        self.answer(s, "@CLIENT 1", "@HELLO|1|V0.7|78|20|20", "@P|1|0|0|0|")
        self.answer(s, "X", "@P|2|1|1|1|w")
        self.answer(s, "L", f"@M|1|{DATE}|BO|1|hello", "@O|0", "@P|2|1|1|1|w")
        self.shows(client, "^> \\*   1 .*hello\n\n(.*\n)* RETURN Read")
        s.close()
        self.shows(client, "^ RETURN Call")
        client.type("\x1b")
        time.sleep(0.5)
        client.type("y")                    # it may ask, for a message that is not posted
        self.assertTrue(client.wait("^FREE", 10), client.console[-500:])
        free = int(re.findall(r"FREE ?(\d+)", client.console)[0])
        print(calls, "calls,", free, "words free")
        self.assertGreater(free, 33000)

    def test_endless(self) -> None:
        """A BBS that sends the client to another forum each time, and one that goes
        on after Q."""
        client, s = self.said_hello()
        client.type("x\r")
        self.answer(s, "X", "@P|2|1|1|0|w")
        for k in range(5):
            self.answer(s, "L", f"@P|2|{2 - k % 2}|1|0|w")
        s.settimeout(0.5)
        self.assertRaises(TimeoutError, s.recv, 1)
        s.settimeout(10)
        client.type("f")
        self.answer(s, "F", "@F|1|1|1|w", "@P|2|1|1|0|w")
        self.shows(client, "^ RETURN Open")
        client.type("\x1b")
        self.answer(s, "Q", "@P|2|1|1|0|w")
        self.shows(client, r"^ The call is ended\.$")
        self.assertEqual(s.recv(10), b"")

    def test_stops(self) -> None:
        """A connection that is reset in the middle of a record."""
        client, s = self.at_menu(f"@M|9|{DATE}|BO|0|nine", "@O|0")
        client.type("\r")
        self.assertEqual(self.line(s), b"R 9\r\n")
        s.sendall(f"@R|9|{DATE}|BO|0||nine\r\n@T| one\r\n@T| tw".encode())
        self.shows(client, "^ one$")
        s.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
        s.close()
        self.shows(client, r"^ The (connection was reset|BBS ended the call)\.(.*\n)* RETURN Call")

    def test_vanishes(self) -> None:
        """The other end is gone while the client sends a message, which is kept."""
        client, s = self.at_menu()
        client.type("pa\r")
        for k in range(1, 13):              # the client's queue has 200 keys
            client.type("x" * 70)
            self.shows(client, f"^{k:2} x{{70}}$")
            client.type("\r")
        client.type("\x1bOP")
        self.answer(s, "P", "@P|3|1|0|0|w")
        self.assertEqual(self.line(s), b"a\r\n")
        s.sendall(b"@P|4|1|0|0|w\r\n")
        client.peer.from_emu = lambda f: None       # the network is gone
        time.sleep(13)                      # TCP SEND waits 10 s, and a look pauses the client
        self.shows(client, r"^ The connection is lost\.\n Your message is kept(.*\n)+ RETURN Call", 45)

    def test_versions(self) -> None:
        """A BBS whose records are of another version."""
        client, s = self.called()
        s.sendall(b"Your name: ")
        self.answer(s, "@CLIENT 1", "@HELLO|2|V9.0|78|20|20")
        self.shows(client, r"^ This BBS needs another version of the client\.$")
        self.assertEqual(s.recv(100), b"")

    def test_silent(self) -> None:
        """ESC while the client waits for one that says nothing."""
        client, s = self.called()
        client.type("\x1b")
        self.shows(client, r"^ The call is ended\.$")
        self.assertEqual(s.recv(100), b"")


class TestBook(Calls):
    """The phone book, and the login."""

    def test_form(self) -> None:
        """A new entry, with each field wrong first, a change, and D; what the file
        has; and the book of the next run."""
        client = self.client(1, CLIENT_LOAD + "RUN\r")
        self.shows(client, r"^  The phone book is empty\. N adds a BBS\.$", START)
        client.type("n")
        self.shows(client, "^Name: *$")
        client.type("\r")
        self.shows(client, r"^ It cannot be empty\.$")
        client.type("S\xf8rens | bo")
        client.type("\r")
        self.shows(client, r"^ It cannot have a \|\.$")
        client.type("\x7f" * 5 + "\r")
        text = self.shows(client, "^Address: *$")
        self.assertNotIn("It cannot", text)
        client.type("a b\r")
        self.shows(client, "^ It is an IP address or a name, with no blanks")
        client.type("\x7f" * 3 + "bbs.example.org\r")
        self.shows(client, "^SSH .Y/N.: Y$")
        client.type("\x7fx\r")
        self.shows(client, "^ Y calls with SSH, and N with telnet")
        client.type("\x7fn\r")
        self.shows(client, "^Port: 2323$")
        client.type("x\r")
        self.shows(client, "^ It is a number from 1 to 65535")
        client.type("\x1b[A")
        self.shows(client, "^SSH .Y/N.: N$")
        client.type("\x1b[A")
        self.shows(client, "^Address: bbs.example.org$")
        client.type("\r\r" + "\x7f" * 5 + "23\r")
        self.shows(client, "^Your user name: *$")
        client.type("bj\xf8rn\r")
        row = r"^>.S\xf8rens {20}bbs\.example\.org {9}tel  23     BJ\xd8RN$"
        self.shows(client, row)
        self.assertEqual(self.book(), "S\xf8rens|bbs.example.org|23|BJ\xd8RN\n")
        client.type("n\x1bnTwo\r10.0.0.2\r\r\r\r")
        self.shows(client, "^> Two .*SSH  2222$")
        client.type("\x1b[A")
        self.shows(client, row)
        client.type("e2\r\r\r\r\r")
        self.shows(client, "^> S\xf8rens2 ")
        self.assertEqual(self.book(), "S\xf8rens2|bbs.example.org|23|BJ\xd8RN\nTwo|10.0.0.2|2222||SSH\n")
        client.type("d")
        self.shows(client, r"^ Delete S\xf8rens2\?$")
        client.type("n")
        self.assertNotIn("Delete S", self.shows(client, "^> S\xf8rens2 (.*\n)+ RETURN Call"))
        client.type("dy")
        self.shows(client, "^> Two ")
        self.assertEqual(self.book(), "Two|10.0.0.2|2222||SSH\n")
        client.type("e\r\r\x7fn\r\r\r")
        self.shows(client, "^> Two .*tel  2323$")
        self.assertEqual(self.book(), "Two|10.0.0.2|2323|\n")
        client.type("\x1b")
        self.shows(client, "^READY")
        client.close()
        client = self.client(1, CLIENT_LOAD + "RUN\r")
        self.shows(client, "^> Two .*\n\n", START)

    def test_file(self) -> None:
        """Lines that are no entries, which stay in the file, and no LF at its end."""
        bad = ["no fields", "|1.2.3.4|2323|", "a|b c|2323|", "a|b|0|", "a|b|x|", "a|b|2323", "a|b|1||ssh", "a|b|1||SHA256:x", "a|b|1||",
               "n" * 25 + "|b|1|", "x" * 300]
        two = "two|b|65535|ANNA|SHA256:" + "k" * 43
        self.put_book("\n".join(["one|1.2.3.4|1|", *bad, "", two]))
        client = self.client(1, CLIENT_LOAD + "RUN\r")
        text = self.shows(client, r"^ Lines of PHONE\.TXT that are no entries: 12$", START)    # one is cut in two
        self.assertRegex(text, r"\n> one .* tel  1\n  two .* SSH  65535  ANNA\n\n")
        client.type("dy")
        self.shows(client, "^> two ")
        self.assertEqual(self.book().split("\n"), [two, *bad[:-1], "x" * 255, "x" * 45, ""])

    def test_full(self) -> None:
        """More lines than the book has room for, so it does not write the file."""
        text = "".join(f"n{k}|b|{k}|\n" for k in range(1, 51))
        self.put_book(text)
        client = self.client(1, CLIENT_LOAD + "RUN\r")
        self.shows(client, r"^ Changes are not kept: PHONE\.TXT has too many lines\.$", START)
        client.type("n")
        self.shows(client, r"^ The phone book is full\.$")
        client.type("dy")
        self.shows(client, "^> n2 ")
        self.shows(client, r"^ Changes are not kept: PHONE\.TXT has too many lines\.$")
        self.assertEqual(self.book(), text)

    def test_no_card(self) -> None:
        """The client typed in, as LOAD has no card: entries work until it ends."""
        with open(CLIENT, encoding="ascii") as f:
            lines = "".join(line.strip() + "\r" for line in f if line.strip())
        client = self.client(1, 'IP "10.0.0.9"\r' + lines + "RUN\r", card=False)
        self.shows(client, "^ Changes are not kept: .*card", START)
        client.type("nTwo\r10.0.0.2\r\x7fn\r\r\r")
        self.shows(client, "^> Two .*2323$")
        client.type("\r")
        self.shows(client, r"^ No BBS answers at 10\.0\.0\.2", 20)

    def test_login(self) -> None:
        """With the BBS: a registration, whose name goes into the book, a login with
        that name after a wrong password, and a change of the password."""
        with tempfile.TemporaryDirectory() as tmp, \
                test_bbs.Bbs(shutil.copy(CARD, tmp), keys=test_bbs.LOAD + test_bbs.FAST + "RUN\r") as bbs:
            self.put_book("My board|10.0.0.2|2323|\n")
            self.assertTrue(bbs.wait("^Port 2323, ", START), bbs.console)
            client = self.client(bbs.port, CLIENT_LOAD + "RUN\r")
            self.shows(client, "^> My board", START)
            client.type("\r")
            self.shows(client, "^ Log in to My board\n(.*\n)*Your name:")
            client.type("anna\r")
            self.shows(client, "^ Register ANNA at My board\n(.*\n)*Register ")
            client.type("n")
            self.shows(client, "^Your name:")
            client.type("anna\r")
            self.shows(client, r"^ There is no user ANNA\.$")
            client.type("y")
            self.shows(client, r"^ Choose a password (.*\n)+New password:")
            client.type("first one\rfirst two\r")
            self.shows(client, r"^ The two are not the same\.$")
            client.type("first one\rfirst one\r")
            text = self.shows(client, "^ RETURN Read")
            self.assertRegex(text, r"^ NICE BBS     My board +ANNA in 1 The wall\n\n\n")
            self.assertEqual(self.book(), "My board|10.0.0.2|2323|ANNA\n")
            client.type("fc")
            self.shows(client, "^ Change the password of ANNA\n(.*\n)*Password:")
            client.type("\x1b")
            self.shows(client, r"^ The password stays as it was\.$")
            client.type("fcfirst one\r")
            self.shows(client, "^New password:")
            client.type("\x1b")
            self.shows(client, r"^ The password stays as it was\.$")
            client.type("fcfirst one\rsecond one\rsecond one\r")
            self.shows(client, r"^ The password is changed\.$")
            client.type("\x1b")
            self.shows(client, "^ RETURN Open")
            client.type("\x1b")
            self.shows(client, r"^> My board .*ANNA\n(.*\n)* The BBS ended the call\.$")
            client.type("\r")               # the same channel again
            self.shows(client, "^ Log in to My board as ANNA\n(.*\n)*Password:")
            client.type("first one\r")
            self.shows(client, r"^ That is not the password\.(.*\n)+Password:")
            client.type("\x1b")             # back to the name, which is not sent again
            self.shows(client, "^Your name:")
            client.type("anna\rsecond one\r")
            self.shows(client, r"^ Welcome, ANNA\.(.*\n)* RETURN Read")
            self.assertNotRegex(bbs.console, r" in \d+$")

    def test_escape(self) -> None:
        """What ESC sends in each state."""
        client, s = self.said_hello()
        client.type("x\r")
        self.line(s)
        for state, forum, sent in ((3, 1, b"/A"), (4, 1, b"/A"), (5, 0, b"N"), (6, 0, b""),
                                   (7, 0, b"/A"), (8, 1, b"/A")):
            s.sendall(b"@P|%d|%d|0|0|w\r\n" % (state, forum))
            client.type("\x1b" if state == 5 else "abc")
            if state != 5:
                self.shows(client, r"^[\w ]+: (abc|\*\*\*)$")
                client.type("\x1b")
            self.assertEqual(self.line(s), sent + b"\r\n")
        s.sendall(b"@P|1|0|0|0|\r\n")
        self.shows(client, "^Your name:")
        client.type("\x1b")
        self.shows(client, r"^ The call is ended\.$")


class TestSshCall(Calls):
    """Calls with SSH, and the key of the BBS."""

    BOARD = "My board|10.0.0.2|2222|"
    FREE = CLIENT_LOAD + '@OVER PRINT "FREE"; FRE(0)\rRUN\r'

    def bbs(self, settings: str = "") -> test_bbs.Bbs:
        tmp = tempfile.mkdtemp(dir=self.tmp)
        bbs = test_bbs.Bbs(shutil.copy(CARD, tmp), keys=test_bbs.LOAD + test_bbs.FAST + settings + "RUN\r")
        self.addCleanup(bbs.close)
        self.assertTrue(bbs.wait("^Port 2323, SSH 2222, ", START), bbs.console)
        found = re.search("^the SSH host key is (SHA256:)\n(.*)$", bbs.console, re.M)
        assert found, bbs.console
        self.key = found[1] + found[2]
        return bbs

    def register(self, client: LinkedClient) -> None:
        self.shows(client, "^Your name:", 20)
        client.type(f"anna\ry{test_bbs.PASSWORD}\r{test_bbs.PASSWORD}\r")
        self.shows(client, "^ RETURN Read", 20)

    def leave(self, client: LinkedClient) -> int:
        """The user leaves the call and the program, which has printed the free words."""
        for shows in ("^ RETURN Open", "^ RETURN Call"):
            client.type("\x1b")
            self.shows(client, shows)
        self.shows(client, r"^ The BBS ended the call\.$")
        client.type("\x1b")
        self.shows(client, "^READY")
        return int(re.findall(r"FREE ?(\d+)", client.console)[0])

    def test_first_call(self) -> None:
        """The key is asked about before anything is sent. N keeps nothing, and Y
        the key, with which the next call goes through."""
        bbs = self.bbs()
        self.put_book(self.BOARD + "|SSH\n")
        client = self.client(bbs.ssh_port, self.FREE, memory="")
        self.shows(client, "^> My board .* SSH  2222", START)
        for _ in range(2):
            client.type("\r")
            text = self.shows(client, "^ Y It is right, keep it   N End the call", 20)
            self.assertIn("\n This is the first call with SSH to this BBS. Its key is\n " + self.key + "\n Ask ", text)
            client.type("x\r")                 # no answers
            time.sleep(0.5)
            client.type("n")
            self.shows(client, r"^ The call is ended\.(.*\n)* RETURN Call")
        self.assertEqual(self.book(), self.BOARD + "|SSH\n")
        client.type("\r")
        self.shows(client, "^ Calling ", 20)
        client.type("y")                        # too early to be an answer
        self.shows(client, "^ Y It is right", 20)
        time.sleep(1)
        self.shows(client, "^ Y It is right")
        client.type("y")
        self.register(client)
        self.assertEqual(self.book(), self.BOARD + "ANNA|" + self.key + "\n")
        for shows in ("^ RETURN Open", r"^ The BBS ended the call\.$"):
            client.type("\x1b")
            self.shows(client, shows)
        client.type("\r")
        self.shows(client, "^ Log in to My board as ANNA\n(.*\n)*Password:", 20)
        client.type(test_bbs.PASSWORD + "\r")
        self.shows(client, r"^ Welcome, ANNA\.(.*\n)* RETURN Read")
        print(self.leave(client), "words free on a MEGA65 with SSH")
        self.assertNotRegex(bbs.console, r" in \d+$")

    def test_another_key(self) -> None:
        """The call ends with no login. SSH set to N and to Y again takes the new key."""
        bbs = self.bbs()
        book = self.BOARD + "ANNA|SHA256:" + "k" * 43 + "\n"
        self.put_book(book)
        client = self.client(bbs.ssh_port, self.FREE, memory="")
        self.shows(client, "^> My board", START)
        client.type("\r")
        text = self.shows(client, r"^ If the BBS has a new key, set SSH to N and then to Y again, with E\.", 20)
        self.assertIn("\n The key is " + self.key + "\n and not the phone book's. It may be another computer, so nothing was sent.\n", text)
        self.assertEqual(self.book(), book)
        client.type("e")
        self.shows(client, "^  Its key: SHA256:k{43}\n  SSH set to N")
        client.type("\r\r\x7fn\r\x1b[A\x7fy\r\r\r")
        self.shows(client, "^> My board .* SSH  2222   ANNA")
        self.assertEqual(self.book(), self.BOARD + "ANNA|SSH\n")
        client.type("\r")
        self.shows(client, "^ Y It is right", 20)

    def test_ends_while_asked(self) -> None:
        bbs = self.bbs("@SET LOGIN = 3\r")
        self.put_book(self.BOARD + "|SSH\n")
        client = self.client(bbs.ssh_port, self.FREE, memory="")
        self.shows(client, "^> My board", START)
        client.type("\r")
        self.shows(client, "^ Y It is right", 20)
        self.shows(client, r"^ (The BBS ended the call|The connection was reset)\.(.*\n)* RETURN Call", 15)
        client.type("\x1b")
        self.shows(client, "^READY")

    def test_no_ssh(self) -> None:
        """What answers does not speak SSH, or nothing answers."""
        server = socket.create_server(("127.0.0.1", 0))
        self.addCleanup(server.close)
        self.put_book(self.BOARD + "|SSH\n")
        client = self.client(server.getsockname()[1], self.FREE, memory="")
        self.shows(client, "^> My board", START)
        client.type("\r")
        server.settimeout(20)
        s, _ = server.accept()
        self.addCleanup(s.close)
        s.sendall(test_bbs.BANNER + b"\r\n" * 60)
        self.shows(client, r"^ SSH protocol error\.(.*\n)* RETURN Call", 30)
        server.close()
        client.type("\r")
        self.shows(client, r"^ (No BBS answers at 10\.0\.0\.2, port 2222|The connection was reset)\.", 20)

    @unittest.skipUnless(os.path.exists(ROM32) and os.path.exists(SSHBIN), "no ROM of the Nexys4DDR, or SSH.BIN")
    def test_nexys(self) -> None:
        """The Nexys4DDR's ROM has no SSH, and gets it from the card's SSH.BIN.
        Without that file telnet works."""
        bbs = self.bbs()
        self.put_book(self.BOARD + "|SSH\n" + "Old|10.0.0.2|2323|\n")
        client = self.client(bbs.ssh_port, self.FREE, rom=ROM32)
        self.shows(client, "^> My board", START)
        client.type("\r")
        self.shows(client, r"^ SSH needs NiceMon's file SSH\.BIN in the folder NICE")
        client.type("\x1b")
        self.shows(client, "^READY")
        client.close()
        subprocess.run(["mcopy", "-i", self.card, SSHBIN, "::NICE/SSH.BIN"], check=True)
        client = self.client(bbs.ssh_port, self.FREE, rom=ROM32)
        self.shows(client, "^> My board", START)
        client.type("\r")
        self.shows(client, "^ Y It is right", 30)
        client.type("y")
        self.register(client)
        free = self.leave(client)
        print(free, "words free on a Nexys4DDR with SSH")
        self.assertGreater(free, 20000)
        self.assertNotRegex(bbs.console, r" in \d+$")
        client.close()
        client = self.client(bbs.port, self.FREE, rom=ROM32)    # telnet, with SSH.BIN there
        self.shows(client, "^> My board", START)
        client.type("\x1b[B\r")
        self.shows(client, "^ Log in to Old\n(.*\n)*Your name:", 20)


def main(argv: List[str]) -> None:
    global CARD
    if len(argv) < 2:
        sys.exit(__doc__)
    CARD = argv.pop(1)
    unittest.main(argv=argv)


if __name__ == "__main__":
    main(sys.argv)
