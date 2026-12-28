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


class TestClient(Calls):
    def test_client_is_as_listed(self) -> None:
        with open(CLIENT, encoding="ascii") as f:
            self.assertEqual(f.read(), listed(CARD, CLIENT), "make format writes it so")

    def test_calls_the_bbs(self) -> None:
        """The BBS itself: its banner, an answer to a line, and its log."""
        with tempfile.TemporaryDirectory() as tmp, \
                test_bbs.Bbs(shutil.copy(CARD, tmp)) as bbs:
            self.assertTrue(bbs.wait("^Port 2323, ", START), bbs.console)
            client = self.client(bbs.port)
            self.shows(client, "^Your name:", START)
            client.type("s\xf8ren\r")
            text = self.shows(client, r"^There is no user S\xd8REN\. Register this name \(Y/N\)\?")
            self.assertRegex(text, r"(?m)^NICE BBS V[\d.]+$")
            client.type("\x1b")
            self.shows(client, "^The call is ended\n+READY")
            self.assertTrue(bbs.wait("hung up", 10), bbs.console)

    def test_text(self) -> None:
        """Letters split over two segments, telnet's options, and the control
        characters, of which none reaches the screen; and a letter that is typed."""
        client, s = self.called()
        s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        for part in (b"\xff\xfd\0\xff", b"\xfb\x01one \xc3", b"\xb8\xc3\x85\r\n", b"t\x1b[2Jw\x07o\xc2\x9b \xc2\xa7\r\n",
                     b"x" * 200 + b"\r\nlast"):
            s.sendall(part)
            time.sleep(0.1)
        text = self.shows(client, "^last")
        self.assertRegex(text, "(?m)^one \xf8\xc5\nt\\[2Jwo \xa7\nx{80}\nx{80}\nx{40}\nlast$")
        client.type("bl\xe5q\x7f\r")
        self.assertEqual(self.line(s), "bl\xe5\r\n".encode())

    def test_keys(self) -> None:
        """The codes of the keys that are no character, and ESC, which ends the call."""
        client, s = self.called(CLIENT_KEYS.replace("RUN\r", '@KEY PRINT "<"; K; ">"\rRUN\r'))
        for k, key in enumerate(("[A", "[B", "[C", "[D", "[H", "[5~", "[6~", "OP", "OR"), 257):
            client.type("\x1b" + key)
            self.shows(client, f"^<{k}>")
        client.type("\x1b[15~a")        # F5, which is dropped
        text = self.shows(client, "^<97>")
        self.assertEqual(len(re.findall("^<", text, re.M)), 10, text)
        client.type("\x1b")
        self.shows(client, "^The call is ended\n+READY")
        self.assertEqual(s.recv(100), b"")

    def test_ends(self) -> None:
        """A BBS that closes the call right after its last lines, all of which
        are read first."""
        client, s = self.called(CLIENT_KEYS.replace("RUN\r", "@OVER SLEEP 3\rRUN\r"))
        text = b"line\r\n" * 1000 + b"Goodbye"
        s.sendall(text)
        s.close()
        # A look at the screen pauses the client, so none before it has the text
        c, end = client.peer.conns[-1], time.monotonic() + 30
        while c.snd_una - c.iss <= len(text) and time.monotonic() < end:
            time.sleep(0.02)
        self.shows(client, "^line\nGoodbye$")
        self.shows(client, "^The BBS ended the call\n+READY")

    def test_no_bbs(self) -> None:
        with socket.create_server(("127.0.0.1", 0)) as server:
            port = server.getsockname()[1]
        client = self.client(port)      # no one listens there any more
        self.shows(client, "^No BBS answers at 10.0.0.2, port 2323\n+READY", START)


def main(argv: List[str]) -> None:
    global CARD
    if len(argv) < 2:
        sys.exit(__doc__)
    CARD = argv.pop(1)
    unittest.main(argv=argv)


if __name__ == "__main__":
    main(sys.argv)
