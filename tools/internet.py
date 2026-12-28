#!/usr/bin/env python3
"""The BBS on the board for days, with its own files, for callers from the
Internet (V0.6, step 7).

Usage: tools/internet.py HOST HOURS DIR [NOREG]

The BBS of this checkout is copied to the card and run with the board's own
files and limits, and the log scrolls on the board's screen (SCRN = 0), so
that the console can be read. NOREG are more names that no one can register,
such as the sysop's own, each between two |.

In DIR:
- console.txt: each line of the console, with the PC's time
- probe.txt: a caller from this PC who logs in every 10 minutes, as PROBE, and
  gives W and Q, with the time of each answer, or what went wrong
- alerts.txt: a line that BASIC trapped, the board's errors, and a probe that
  failed; these are printed too
- summary.txt: once an hour, the free words and the kinds of the log's lines
- probe.pw: the probe's password, made at the first run

At the end, or at CTRL-C or a kill, the server stops with Q, and BBS.LOG comes to DIR.
"""

import collections
import os
import re
import secrets
import signal
import socket
import sys
import threading
import time
from typing import Counter, List, Optional

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from board import Board, sd  # noqa: E402
from bridge import BBS_PORT  # noqa: E402
from soak import MEMORY, plain, prepare  # noqa: E402

PROBE = "probe"
EVERY = 600
BANNER = "Your name: "
FIRST = 60                              # seconds from the start to the first probe
# With more than one forum the prompt has the number and the name of one
PROMPT = r"\r\n(\d [^\r\n]*)?> $"
NOREG = "|SYSOP|ROOT|ADMIN|GUEST|"


class Internet:
    def __init__(self, host: str, folder: str, noreg: str) -> None:
        self.host = host
        self.dir = folder
        self.noreg = noreg
        os.makedirs(folder, exist_ok=True)
        self.lock = threading.Lock()
        self.stop = threading.Event()
        self.kinds: Counter[str] = collections.Counter()
        self.free: List[int] = []
        path = os.path.join(folder, "probe.pw")
        if not os.path.exists(path):
            with open(path, "w") as f:
                f.write(secrets.token_urlsafe(18) + "\n")
        with open(path) as f:
            self.password = f.read().strip()

    def write(self, name: str, line: str, show: bool = False) -> None:
        stamp = time.strftime("%Y-%m-%d %H:%M:%S")
        with self.lock, open(os.path.join(self.dir, name), "a", encoding="utf-8") as f:
            f.write(f"{stamp}  {line}\n")
        if show:
            print(f"{stamp}  {line}", flush=True)

    def alert(self, line: str) -> None:
        self.write("alerts.txt", line, show=True)

    # The probe

    def until(self, s: socket.socket, *ends: str) -> str:
        data = b""
        while True:
            text = plain(data)
            if any(re.search(e, text) if e == PROMPT else text.endswith(e) for e in ends):
                return text
            part = s.recv(4096)
            if not part:
                return text
            data += part

    def probe(self) -> None:
        start = time.monotonic()
        try:
            with socket.create_connection((self.host, BBS_PORT), timeout=60) as s:
                text = self.until(s, BANNER)
                if not text.endswith(BANNER):
                    if "The board is full" in text:
                        self.write("probe.txt", "full")
                        return
                    raise RuntimeError(f"no banner: {text[-200:]!r}")
                banner = time.monotonic() - start
                s.sendall(PROBE.encode() + b"\r\n")
                text = self.until(s, "Password: ", "(Y/N)? ", PROMPT)
                if text.endswith("(Y/N)? "):
                    s.sendall(b"y\r\n")
                    self.until(s, "Password: ")
                    s.sendall(self.password.encode() + b"\r\n")
                    self.until(s, "Again: ")
                    text = "Password: "
                if not text.endswith("Password: "):
                    raise RuntimeError(f"no password asked: {text[-200:]!r}")
                s.sendall(self.password.encode() + b"\r\n")
                t = time.monotonic()
                text = self.until(s, PROMPT)
                login = time.monotonic() - t
                if f"Welcome, {PROBE.upper()}." not in text:
                    raise RuntimeError(f"no welcome: {text[-200:]!r}")
                wrong = re.search(r"There (?:was|were) (\d+) wrong", text)
                t = time.monotonic()
                s.sendall(b"w\r\n")
                text = self.until(s, PROMPT)
                who = time.monotonic() - t
                on = len(re.findall(r"^\S.* \d+:\d\d:\d\d ", text, re.M))
                s.sendall(b"q\r\n")
                text = self.until(s, "\0\0")
                if "Goodbye" not in text:
                    raise RuntimeError(f"no goodbye: {text[-200:]!r}")
                self.write("probe.txt", f"ok, banner {banner:.2f} s, login {login:.2f} s, "
                                        f"W {who:.2f} s, on {on}"
                                        + (f", wrong passwords {wrong.group(1)}" if wrong else ""))
        except (OSError, RuntimeError) as e:
            self.write("probe.txt", f"FAILED {type(e).__name__}: {e}")
            self.alert(f"the probe failed: {type(e).__name__}: {e}")

    def prober(self) -> None:
        wait = FIRST
        while not self.stop.wait(wait):
            self.probe()
            wait = EVERY

    # The console

    def line(self, line: str) -> None:
        self.write("console.txt", line)
        found = re.match(r"^free ?(\d+)$", line)
        if found:
            self.free.append(int(found.group(1)))
            return
        if re.search(r" in \d+$|error", line, re.I):
            self.alert(f"BOARD {line}")
        # The kind of a line of the log: the time, the channel, the address,
        # and the numbers go
        kind = re.sub(r"^[\d:]+\s+\d?\s*(\d+\.\d+\.\d+\.\d+)?\s*", "", line)
        kind = re.sub(r"\d+", "n", kind)
        with self.lock:
            self.kinds[kind] += 1

    def summary(self) -> None:
        with self.lock:
            kinds = "; ".join(f"{n} {k}" for k, n in self.kinds.most_common(25))
        free = self.free
        self.write("summary.txt", f"free {free[0] if free else '?'} first, "
                                  f"{min(free) if free else '?'} least, {free[-1] if free else '?'} last, "
                                  f"{len(free)} reads; lines: {kinds}")

    def run(self, hours: float) -> None:
        prepare(self.host)
        keys = ('LOAD "/BBS/SERVER"\r' + MEMORY
                + f'@SET SCRN = 0: NOREG$ = "{NOREG}{self.noreg.strip("|")}|"\rRUN\r'
                if self.noreg else 'LOAD "/BBS/SERVER"\r' + MEMORY + "@SET SCRN = 0\rRUN\r")
        self.alert(f"start, {hours} h, on {self.host}, port {BBS_PORT}")
        with Board(self.host, keys, files=False) as board:
            if not board.wait(f"^Port {BBS_PORT}, ", 300):
                self.alert("no start: " + board.console[-500:])
                return
            for line in board.console.split("\n")[:-1]:
                self.line(line)
            board.console = board.console.split("\n")[-1]
            prober = threading.Thread(target=self.prober, daemon=True)
            prober.start()
            end = time.monotonic() + hours * 3600
            report = time.monotonic() + 3600
            try:
                while time.monotonic() < end:
                    board.wait("^$a", 1)    # reads the console for a second
                    lines = board.console.split("\n")
                    board.console = lines[-1]
                    for line in lines[:-1]:
                        self.line(line)
                    if time.monotonic() > report:
                        report += 3600
                        self.summary()
            except KeyboardInterrupt:
                self.alert("stopped by CTRL-C")
            self.stop.set()
            board.type("Q")
            board.wait("^READY", 30)
            for line in board.console.split("\n"):
                self.line(line)
            self.summary()
        res = sd(self.host, "get", "BBS/BBS.LOG", os.path.join(self.dir, "BBS.LOG"))
        self.alert("end" + (", no log file: " + res.stderr.decode() if res.returncode else ""))


def main(argv: List[str]) -> None:
    if len(argv) < 4:
        sys.exit(__doc__)
    # A run in the background has no CTRL-C, so kill does the same
    signal.signal(signal.SIGTERM, signal.default_int_handler)
    noreg: Optional[str] = argv[4] if len(argv) > 4 else None
    Internet(argv[1], argv[3], noreg or "").run(float(argv[2]))


if __name__ == "__main__":
    main(sys.argv)
