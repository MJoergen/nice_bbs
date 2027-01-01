#!/usr/bin/env python3
"""The BBS on the board, with the interface of bridge.py's Bbs, for the tests.

It is reached over the debug link on Ethernet, whose console types the
lines and reads what the board prints, and callers connect to its port
2323. Files go to the card with NiceMonMEGA65's nicemon.py. The files of a
run are TEST, TEST_LOG, TEST_USERS, TEST_LIST, TEST_SEEN, and those of the forums, which
start with TEST_PREFIX, so the board's own files are never touched.
"""

import os
import re
import socket
import subprocess
import sys
import time
from typing import List

# bridge puts NiceMonMEGA65's tools in the path
from bridge import BBS_PORT, CONTROL, NICEMON, PAUSE, SSH_PORT, holes, read_screen
from lib.boardlink import ETH_PORT, Eth, Link  # noqa: E402
from places import numbered

TEST = "TEST.MSG"
TEST_LOG = "TEST.LOG"
TEST_USERS = "TEST.USR"
TEST_LIST = "TEST.FRM"
TEST_SEEN = "TEST.SEN"
TEST_PREFIX = "TEST"
BREAK = b"\x03"
LOAD_LINE = 'LOAD "/BBS/SERVER"\r'
HIMEM = 0x5C800                         # BASIC's default on the MEGA65, NiceMon V4.0.1


def sd(host: str, *args: str) -> "subprocess.CompletedProcess[bytes]":
    """nicemon.py sd, on the card of the board; no link may be open."""
    return subprocess.run([sys.executable, os.path.join(NICEMON, "tools", "nicemon.py"),
                           "sd", "--eth", host, *args], capture_output=True)


class Board:
    port = BBS_PORT
    ssh_port = SSH_PORT

    def __init__(self, host: str, keys: str, files: bool = True) -> None:
        """Stops what runs, and types keys, which are as bridge.py's KEYS:
        the address is the board's own, and RUN gets the line for the files
        of the tests, unless files is False: then the BBS has its own."""
        self.connect(host)
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
            s.connect((host, 1))
            self.caller: str = s.getsockname()[0]
        self.stop()
        # A lower HIMEM stays after the program that set it
        self.type(f"NEW\rHIMEM = {HIMEM}\r")
        keys = re.sub(r'^IP "[^"]*"\r', "", keys)
        # The files of the tests, before the tests' own settings, which may change them
        line = (f'@SET WALL$ = "{TEST}": LOGF$ = "{TEST_LOG}": USER$ = "{TEST_USERS}": SEEN$ = "{TEST_SEEN}": '
                f'FORUM$ = "{TEST_LIST}": FPRE$ = "{TEST_PREFIX}": PORT = {BBS_PORT}\r')
        if not files:
            line = f"@SET PORT = {BBS_PORT}\r"
        if LOAD_LINE in keys:
            keys = keys.replace(LOAD_LINE, LOAD_LINE + line, 1)
        else:
            keys = keys.replace("RUN\r", line + "RUN\r", 1)
        # The LOAD reads no keys for some seconds, and the buffer of the keys
        # would be full before its end
        keys = numbered(keys)
        load, found, rest = keys.partition(LOAD_LINE)
        self.type(load + found)
        if found and not self.wait(r'^LOAD "/BBS/SERVER"\nREADY\.$', 30):
            raise RuntimeError("the LOAD did not end: " + self.console)
        self.type(rest)

    @classmethod
    def running(cls, host: str) -> "Board":
        """The board with what runs there, which goes on: nothing is typed."""
        board = cls.__new__(cls)
        board.connect(host)
        return board

    def connect(self, host: str) -> None:
        self.host = host
        self.text = ""
        self.closed = False
        self.link = Link(Eth(ETH_PORT, host))
        control = self.link.read_word(CONTROL)
        if control & PAUSE:             # by a link that broke off
            self.link.control(control & ~PAUSE)

    def let_go(self) -> None:
        """Closes the link, and what runs on the board goes on."""
        if not self.closed:
            self.closed = True
            self.link.close()

    @property
    def console(self) -> str:
        """What the board printed, up to now."""
        if not self.closed:
            self.link.poll(0.005)
            self.text += self.link.take_console().decode("latin-1").replace("\r", "")
        return self.text

    @console.setter
    def console(self, text: str) -> None:
        self.text = text

    def type(self, keys: str) -> None:
        self.link.send_console(keys.encode("latin-1"))

    def screen(self) -> List[str]:
        return read_screen(self.link)

    def holes(self) -> int:
        return holes(self.link)

    def stop(self) -> None:
        """To READY. in the folder NICE, whatever ran before. The board may
        drop what comes right after the close of the link before this one,
        as the close ends the line's input, and BASIC reads what is on the
        screen's row after it too, so it is asked again. The screen is
        cleared, so that the lines after it find no old text."""
        for k in range(10):
            self.link.send_console(BREAK)
            self.wait("^READY", 0.3)
            self.type(f'CLS: CD "/": PRINT "AT"; " NICE"; {k}\r')
            if self.wait(rf"^AT NICE{k}\nREADY\.\n", 2):
                self.console = ""
                return
        raise RuntimeError("the board has no READY.: " + self.console)

    def wait(self, pattern: str, seconds: float = 20, count: int = 1) -> bool:
        """Whether the console shows the pattern count times in time."""
        end = time.monotonic() + seconds
        while True:
            self.link.poll(0.02)
            if len(re.findall(pattern, self.console, re.M)) >= count:
                return True
            if time.monotonic() > end:
                return False

    def close(self) -> None:
        if self.closed:
            return
        try:
            self.stop()
        finally:
            self.closed = True
            self.link.close()

    def __enter__(self) -> "Board":
        return self

    def __exit__(self, *_: object) -> None:
        self.close()
