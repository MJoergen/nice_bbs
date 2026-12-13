#!/usr/bin/env python3
"""Run the tests of test_bbs.py on the board, with its card and its network.

Usage: tests/test_board.py HOST

HOST is the board's IP address. What runs on the board is stopped, and
src/bbs.bas is copied to NICE/BBS on its card, as "make put" does. The
messages are in TEST.MSG there, which is deleted at the end. Left out are
the tests of a peer that vanishes, of a full card, and of no card. The
test of the times prints them.
"""

import os
import re
import sys
import tempfile
import unittest
from typing import List

import test_bbs
from test_bbs import LOAD, SOURCE

# test_bbs has put tools/ in the path
from board import TEST, Board, sd

HOST = ""


def delete_wall() -> None:
    sd(HOST, "del", "BBS/" + TEST)      # it may not be there
    if TEST.encode() in sd(HOST, "ls", "BBS").stdout:
        raise RuntimeError(f"{TEST} is still on the card")


def setUpModule() -> None:
    with Board(HOST, "DIR\r") as board:  # mounts the card, as sd needs
        if not board.wait("^Files: .*\nREADY"):
            raise RuntimeError(board.console)
    for args in (("mkdir", "BBS"), ("put", SOURCE, "BBS/BBS.BAS")):
        res = sd(HOST, *args)
        if res.returncode:
            raise RuntimeError(res.stderr.decode())


def tearDownModule() -> None:
    delete_wall()


class TestBbs(test_bbs.TestBbs):
    test_source_is_as_listed = None     # type: ignore[assignment]
    test_vanished = None                # type: ignore[assignment]

    def boot(self, keys: str) -> Board:  # type: ignore[override]
        board = Board(HOST, keys)
        self.addCleanup(board.close)
        return board


class TestSession(test_bbs.TestSession):
    WALL = TEST
    test_gone = None                    # type: ignore[assignment]
    boot = TestBbs.boot                 # type: ignore[assignment]

    def setUp(self) -> None:
        delete_wall()


class TestStore(test_bbs.TestStore):
    WALL = TEST
    test_card_full = None               # type: ignore[assignment]
    test_no_card = None                 # type: ignore[assignment]

    def setUp(self) -> None:
        delete_wall()

    def boot(self, keys: str, card: bool) -> Board:  # type: ignore[override]
        return Board(HOST, keys)

    def put(self, data: bytes, name: str = "") -> None:
        with tempfile.NamedTemporaryFile() as f:
            f.write(data)
            f.flush()
            res = sd(HOST, "put", f.name, "BBS/" + TEST)
        self.assertEqual(res.returncode, 0, res.stderr)

    def wall(self) -> bytes:
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "wall")
            res = sd(HOST, "get", "BBS/" + TEST, path)
            self.assertEqual(res.returncode, 0, res.stderr)
            with open(path, "rb") as f:
                return f.read()

    def test_time_of_output(self) -> None:
        """Prints how long PROCSEND takes for a page of 20 lines of 78, in ms,
        on a closed channel, so without the network."""
        for name, code in (("ASCII", 120), ("Danish", 248)):
            out = self.run_lines(
                f"A$ = STRING$(78, CHR$({code})) + NL$: T = TI",
                "FOR M = 1 TO 20: PROCSEND(1, A$): NEXT M",
                'PRINT "time "; (TI - T) / 1000; " "; FAIL')
            took = re.search(r"^time (\S+) 0$", out, re.M)
            assert took, out
            print(f"\na page of {name}: {took[1]} ms", end="", flush=True)

    def test_times(self) -> None:
        """Prints how long the card holds the loop up, in ms."""
        body = (b" " + b"x" * 60 + b"\n") * 5
        for count in (10, 100, 1000):
            self.put(b"".join(b"@1|%d|2026-12-13 14:30:00|BO|5|310|subject\n" % n + body
                              for n in range(1, count + 1)))
            out = self.run_lines(
                "T = TI: PROCSCAN: T1 = TI - T",
                "T = TI: FOR M = 1 TO 10: PROCHEAD(MTOP + 1 - M): NEXT M: T2 = (TI - T) / 10",
                "T = TI: PROCFETCH(1, MTOP): T3 = TI - T",
                'T = TI: PROCPOST(1, "BO", "subject"): T4 = TI - T',
                'PRINT "times "; T1 / 1000; " "; T2 / 1000; " "; T3 / 1000; " "; T4 / 1000; " "; FAIL')
            times = re.search(r"^times (\S+) (\S+) (\S+) (\S+) 0$", out, re.M)
            assert times, out
            print("\n%d messages: scan %s, a header %s, a message %s, a post %s ms"
                  % (count, *times.groups()), end="", flush=True)


def main(argv: List[str]) -> None:
    global HOST
    if len(argv) < 2:
        sys.exit(__doc__)
    HOST = argv.pop(1)
    unittest.main(argv=argv)


if __name__ == "__main__":
    main(sys.argv)
