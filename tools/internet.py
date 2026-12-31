#!/usr/bin/env python3
"""The BBS on the board for days, with its own files, for callers from the
Internet (V0.6, step 7).

Usage: tools/internet.py HOST HOURS DIR [NOREG]
       tools/internet.py --pick-up HOST HOURS DIR

The BBS of this checkout is copied to the card and run with the board's own
files and limits, and the log scrolls on the board's screen (SCRN = 0), so
that the console can be read. NOREG are more names that no one can register,
such as the sysop's own, each between two |.

In DIR:
- console.txt: each line of the console, with the PC's time
- probe.txt: a caller from this PC who logs in every 10 minutes, as PROBE, over
  telnet and then over SSH, and gives W and Q, with the time of each answer, or
  what went wrong
- alerts.txt: a line that BASIC trapped, the board's errors, and a probe that
  failed; these are printed too
- summary.txt: once an hour, the free words and the kinds of the log's lines
- probe.pw: the probe's password, made at the first run
- known_hosts: the board's host key, of the first call. With another one the
  probe fails.

After HOURS the server stops with Q, and BBS.LOG comes to DIR. CTRL-C, a kill, or the
end of the PC's session lets go: the watcher ends, and the BBS runs on, with its log
on its own card, so that the PC can start again meanwhile. --pick-up watches a BBS
that runs already, and starts and types nothing. HOURS counts from then, and 0 stops
the BBS at once. The console's lines in between are lost, but not those of BBS.LOG.
"""

import collections
import os
import re
import secrets
import signal
import socket
import subprocess
import sys
import threading
import time
from typing import Counter, List, Optional

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from board import TEST_LOG, Board, sd  # noqa: E402
from bridge import BBS_PORT, SSH_PORT  # noqa: E402
from soak import MEMORY, plain, prepare  # noqa: E402
from sshcall import SshSocket  # noqa: E402

PROBE = "probe"
EVERY = 600
BANNER = "Your name: "
FIRST = 60                              # seconds from the start to the first probe
# With more than one forum the prompt has the number and the name of one
PROMPT = r"\r\n(\d [^\r\n]*)?> $"
FILES = False                           # True keeps to the files of the tests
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

    def call(self, ssh: bool) -> socket.socket:
        if ssh:
            return SshSocket(self.host, SSH_PORT, timeout=60, known=os.path.join(self.dir, "known_hosts"))
        return socket.create_connection((self.host, BBS_PORT), timeout=60)

    def probe(self, ssh: bool) -> None:
        via = "SSH" if ssh else "telnet"
        start = time.monotonic()
        try:
            with self.call(ssh) as s:
                text = self.until(s, BANNER)
                if not text.endswith(BANNER):
                    if "The board is full" in text:
                        self.write("probe.txt", f"{via} full")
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
                if isinstance(s, SshSocket) and s.ssh.wait(10) != 0:
                    raise RuntimeError(f"ssh ended with {s.ssh.returncode}")
                self.write("probe.txt", f"{via} ok, banner {banner:.2f} s, login {login:.2f} s, "
                                        f"W {who:.2f} s, on {on}"
                                        + (f", wrong passwords {wrong.group(1)}" if wrong else ""))
        except (OSError, RuntimeError, subprocess.TimeoutExpired) as e:
            self.write("probe.txt", f"{via} FAILED {type(e).__name__}: {e}")
            self.alert(f"the probe over {via} failed: {type(e).__name__}: {e}")

    def prober(self, wait: float) -> None:
        while not self.stop.wait(wait):
            for ssh in (False, True):
                self.probe(ssh)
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

    def started(self) -> Optional[Board]:
        """The BBS of this checkout, freshly started."""
        prepare(self.host)
        keys = ('LOAD "/BBS/SERVER"\r' + MEMORY
                + f'@SET SCRN = 0: NOREG$ = "{NOREG}{self.noreg.strip("|")}|"\rRUN\r'
                if self.noreg else 'LOAD "/BBS/SERVER"\r' + MEMORY + "@SET SCRN = 0\rRUN\r")
        board = Board(self.host, keys, files=FILES)
        if board.wait(f"^Port {BBS_PORT}, ", 300):
            return board
        self.alert("no start: " + board.console[-500:])
        board.close()
        return None

    def take(self, board: Board) -> None:
        """The whole lines of the console."""
        lines = board.console.split("\n")
        board.console = lines[-1]
        for line in lines[:-1]:
            self.line(line)

    def quit(self, board: Board) -> bool:
        """Stops the server. The first key after another link's close may be lost."""
        for _ in range(3):
            board.type("Q")
            if board.wait("^The server is stopped", 15):
                board.wait("^READY", 10)
                return True
        return False

    def run(self, hours: float, pick_up: bool = False) -> None:
        self.alert(f"{'pick up' if pick_up else 'start'}, {hours} h, on {self.host}, port {BBS_PORT}")
        board = Board.running(self.host) if pick_up else self.started()
        if board is None:
            return
        stopped = False
        try:
            end = time.monotonic() + hours * 3600
            report = time.monotonic() + 3600
            if hours > 0:
                threading.Thread(target=self.prober, args=(0 if pick_up else FIRST,), daemon=True).start()
            while time.monotonic() < end:
                board.wait("^$a", 1)        # reads the console for a second
                self.take(board)
                if time.monotonic() > report:
                    report += 3600
                    self.summary()
            self.stop.set()
            stopped = self.quit(board)
            self.take(board)
            if not stopped:
                self.alert("the BBS did not stop, and may run on")
        except KeyboardInterrupt:
            self.alert("let go, and the BBS runs on")
        except Exception as e:
            self.alert(f"let go, as the watcher failed: {type(e).__name__}: {e}")
            raise
        finally:
            self.stop.set()
            if stopped:
                board.close()
            else:
                board.let_go()              # never a stop, whatever ended the watch
            self.summary()
        if stopped:
            name = TEST_LOG if FILES else "BBS.LOG"
            res = sd(self.host, "get", f"BBS/{name}", os.path.join(self.dir, "BBS.LOG"))
            self.alert("end" + (", no log file: " + res.stderr.decode() if res.returncode else ""))


def main(argv: List[str]) -> None:
    pick_up = argv[1:2] == ["--pick-up"]
    args = argv[2:] if pick_up else argv[1:]
    if len(args) != 3 and (pick_up or len(args) != 4):
        sys.exit(__doc__)
    # What ends the PC's session, or a run in the background, lets go as CTRL-C does
    for sig in (signal.SIGTERM, signal.SIGHUP):
        signal.signal(sig, signal.default_int_handler)
    host, hours, folder = args[:3]
    Internet(host, folder, args[3] if len(args) > 3 else "").run(float(hours), pick_up)


if __name__ == "__main__":
    main(sys.argv)
