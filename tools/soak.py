#!/usr/bin/env python3
"""A run of hours on the board, with callers from this PC who log in, read,
post, and hang up at random (V0.6, step 5).

Usage: tools/soak.py [--ssh | --mixed] HOST HOURS [REPORT] [SEED]

The BBS is copied to the card and run with the files of the tests, as
tools/board.py starts it, and with its own limits, but AREG, as every caller
comes from this one address. The log scrolls on the board's screen
(SCRN = 0), so that the console can be read, and the words that are free are
printed once a minute while no caller is on. Two callers are on at most, as
ASES allows. Each does what a caller does, with a pause before each line, and
some never quit and are logged off after IDLE. What any caller got that it
did not expect, a line that took more than a minute, and an error that BASIC
trapped, are written to REPORT, with a line of counts every ten minutes, and
at the end the counts of the log file's kinds of lines. The board is left at
READY., with the files of the run on its card. With --ssh, one of the two callers
at a time comes over SSH, with OpenSSH's ssh, and the other over telnet.

--mixed is hard on BASIC's heap: three callers, each of whom takes telnet or SSH
at random for each call, whose channels need blocks of different sizes, with
pauses of a second or so, and limits that let them. Every four minutes they all
leave, and the free words are noted with the words of the heap's holes.
"""

import collections
import os
import random
import re
import socket
import sys
import tempfile
import threading
import time
from typing import Counter, Dict, List, Optional, Set, Tuple

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from board import TEST_LOG, Board, sd  # noqa: E402
from bridge import BBS_PORT as PORT, SSH_PORT, holes  # noqa: E402
from sshcall import SshSocket  # noqa: E402

SOURCE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "src", "server.bas")
PROMPT = "\r\n> "
PASSWORD = "a soak of the board"
USERS = [f"caller {k}" for k in range(1, 9)]
UPOST = 10                              # as on the board
WORDS = ("the board of BASIC runs a day long and all callers read what others "
         "post here, også æøå, with a line of 78 characters at most").split()
# The free words, printed once a minute while no caller is on, with those of
# the log's latest lines, whose length depends on what happened
MEMORY = ('@START TQ = 0\r'
          '@ROUND IF TI > TQ AND UP(1) + UP(2) + UP(3) + UP(4) = 0 THEN TQ = TI + 6E7: M9 = FRE(0): '
          'FOR K9 = 0 TO LGN - 1: M9 += LEN(LG$(K9)): NEXT K9: PRINT "free"; M9\r')
KEYS = 'LOAD "/BBS/SERVER"\r' + MEMORY + "@SET SCRN = 0: AREG = 10\rRUN\r"
MIXED = ('LOAD "/BBS/SERVER"\r' + MEMORY.replace("6E7", "3E6")
         + "@SET SCRN = 0: AREG = 10: ASES = 3: ACON = 10000: UPOST = 10000: IDLE = 1\rRUN\r")
QUIET = 240                             # seconds between the times with no caller, with --mixed
REFUSED = {"full": "The board is full", "connections": "Too many connections",
           "sessions": "callers from your address already"}


def plain(data: bytes) -> str:
    """The text without telnet's options."""
    return re.sub(rb"\xff[\xfb-\xfe].", b"", data, flags=re.S).decode("utf-8", "replace")


class Unexpected(Exception):
    pass


def prepare(host: str) -> None:
    """The BBS of this checkout on the board's card, without the files of
    an earlier run."""
    with Board(host, "DIR\r") as board:  # mounts the card, as sd needs
        if not board.wait("^Files: .*\nREADY"):
            raise RuntimeError(board.console)
    sd(host, "mkdir", "BBS")
    res = sd(host, "put", SOURCE, "BBS/SERVER.BAS")
    if res.returncode:
        raise RuntimeError(res.stderr.decode())
    for name in re.findall(r"\bTEST\w*\.\w+", sd(host, "ls", "BBS").stdout.decode("latin-1")):
        sd(host, "del", "BBS/" + name)


class Soak:
    def __init__(self, host: str, report: str, seed: int, ssh: bool, mixed: bool = False) -> None:
        self.host = host
        self.ssh = ssh
        self.mixed = mixed
        # The most seconds before a line and before a call, and after a refusal
        self.line, self.between, self.refused = (2.0, 5.0, 2.0) if mixed else (15.0, 90.0, 60.0)
        self.upost = 10000 if mixed else UPOST
        self.go = threading.Event()     # cleared, no new call starts
        self.go.set()
        self.out = open(report, "a", encoding="utf-8")
        self.rnd = random.Random(seed)
        self.lock = threading.Lock()
        self.stop = threading.Event()
        self.count: Counter[str] = collections.Counter()
        self.slowest = 0.0
        self.registered: Set[str] = set()
        # Each user's window of posts, as the board counts them: when its
        # first post was, and the posts in it, which last an hour
        self.posts: Dict[str, Tuple[float, int]] = collections.defaultdict(lambda: (0.0, 0))
        self.top = 0                    # the highest message seen in a list
        self.busy: Set[str] = set()          # the users who are on
        self.start = time.monotonic()

    def note(self, line: str) -> None:
        with self.lock:
            stamp = time.strftime("%Y-%m-%d %H:%M:%S")
            self.out.write(f"{stamp}  {line}\n")
            self.out.flush()
            print(f"{stamp}  {line}", flush=True)

    def add(self, what: str, n: int = 1) -> None:
        with self.lock:
            self.count[what] += n

    # One caller

    def until(self, s: socket.socket, *ends: str, timed: bool = True) -> Tuple[str, str]:
        """The text up to one of ends, and which; '' when the board closed.
        timed: whether the wait counts as the time of an answer."""
        data = b""
        start = time.monotonic()
        while True:
            text = plain(data)
            for end in ends:
                if text.endswith(end):
                    if timed:
                        self.slow(time.monotonic() - start)
                    return text[:-len(end)], end
            try:
                part = s.recv(4096)
            except socket.timeout:
                raise Unexpected(f"no answer in {s.gettimeout():.0f} s after: {text[-300:]!r}")
            except ConnectionResetError:
                part = b""
            if not part:
                if timed:
                    self.slow(time.monotonic() - start)
                return text, ""
            data += part

    def slow(self, seconds: float) -> None:
        with self.lock:
            self.slowest = max(self.slowest, seconds)
        if seconds > 10:
            self.add("answers over 10 s")

    def ask(self, s: socket.socket, line: str, *ends: str) -> Tuple[str, str]:
        time.sleep(self.rnd.uniform(min(0.5, self.line / 10), self.line))
        s.sendall(line.encode() + b"\r\n")
        text, end = self.until(s, *(ends or (PROMPT,)))
        if not end:
            raise Unexpected(f"closed after {line!r}: {text[-300:]!r}")
        return text, end

    def pick_user(self) -> Optional[str]:
        with self.lock:
            free = [u for u in USERS if u not in self.busy]
            if not free:
                return None
            user = self.rnd.choice(free)
            self.busy.add(user)
            return user

    def connect(self, ssh: bool) -> socket.socket:
        if ssh:
            self.add("calls with SSH")
            return SshSocket(self.host, SSH_PORT, timeout=90)
        return socket.create_connection((self.host, PORT), timeout=90)

    def call(self, ssh: bool) -> None:
        user = self.pick_user()
        if user is None:
            return
        try:
            with self.connect(ssh) as s:
                self.session(s, user)
        except (ConnectionRefusedError, ConnectionResetError, socket.timeout) as e:
            # NiceMon drops a SYN that finds no channel that listens
            self.add(f"connect: {type(e).__name__}")
        finally:
            with self.lock:
                self.busy.discard(user)

    def session(self, s: socket.socket, user: str) -> None:
        self.add("calls")
        text, end = self.until(s, "Your name: ")
        if not end:
            for kind, words in REFUSED.items():
                if words in text:
                    self.add(f"refused: {kind}")
                    time.sleep(self.refused)  # and so the minute of ACON ends
                    return
            if not text and isinstance(s, SshSocket):  # which gets no text
                self.add("refused with SSH")
                time.sleep(self.refused)
                return
            raise Unexpected(f"no banner: {text!r}")
        if self.rnd.random() < 0.01:    # one who never logs in
            self.add("no login")
            text, end = self.until(s, "\0\0", timed=False)  # up to the close
            if "did not log in in time" not in text:
                raise Unexpected(f"not logged off: {text[-300:]!r}")
            return
        text, end = self.ask(s, user, "Password: ", "(Y/N)? ")
        if end == "(Y/N)? ":
            self.ask(s, "y", "Password: ")
            self.ask(s, PASSWORD, "Again: ")
            self.registered.add(user)
            self.add("registered")
        text, end = self.ask(s, PASSWORD)
        if f"Welcome, {user.upper()}. " not in text:
            raise Unexpected(f"no welcome for {user}: {text!r}")
        self.add("logins")
        for _ in range(self.rnd.randint(1, 10)):
            self.command(s, user)
        way = self.rnd.random()
        if way < 0.6:
            time.sleep(self.rnd.uniform(min(0.5, self.line / 10), self.line))
            s.sendall(b"q\r\n")
            text, end = self.until(s, "\0\0")  # up to the close
            if "Goodbye" not in text:
                raise Unexpected(f"no goodbye: {text[-300:]!r}")
            self.add("quit")
        elif way < 0.98:
            self.add("hung up")         # with the socket's close
        else:
            self.add("idle")
            s.settimeout(7 * 60)
            text, end = self.until(s, "\0\0", timed=False)
            if "idle for too long" not in text:
                raise Unexpected(f"not logged off when idle: {text[-300:]!r}")

    def command(self, s: socket.socket, user: str) -> None:
        kind = self.rnd.choices(["l", "r", "n", "w", "?", "f", "p", "a"], [3, 4, 2, 1, 1, 1, 2, 1])[0]
        if kind in ("p", "a"):
            self.post(s, user, kind)
            return
        line = kind
        if kind == "r":
            line = f"r {self.rnd.randint(1, max(1, self.top))}"
        if kind == "l" and self.top > 20 and self.rnd.random() < 0.3:
            line = f"l {self.rnd.randint(1, self.top)}"
        text, _ = self.ask(s, line)
        numbers = [int(n) for n in re.findall(r"^ *(\d+)  ", text, re.M)]
        if kind == "l" and numbers:
            self.top = max(self.top, *numbers)
        self.add(f"command {kind}")

    def post(self, s: socket.socket, user: str, kind: str) -> None:
        now = time.monotonic()
        start, count = self.posts[user]
        over = now - start - 3600
        # The board's clock and this one's differ a little at the window's end
        unsure = abs(over) < 10
        full = count >= self.upost and over < 0
        if kind == "a":
            line = f"a {self.rnd.randint(1, self.top)}" if self.top else "a"
            text, end = self.ask(s, line, " 1: ", PROMPT)
        else:
            text, end = self.ask(s, "p", "Subject: ", PROMPT)
            if end == "Subject: ":
                subject = " ".join(self.rnd.choices(WORDS, k=self.rnd.randint(1, 6)))
                text, end = self.ask(s, subject, " 1: ")
        if end == PROMPT:
            if "You may post" in text:
                if not full and not unsure:
                    raise Unexpected(f"refused after {count} posts in the window: {text!r}")
                self.add("posts refused")
            elif " is full." in text:
                self.add("posts refused, the forum is full")
            elif "There is no message" in text or "No message was read" in text:
                self.add("answers to no message")
            else:
                raise Unexpected(f"no subject or body after {kind}: {text!r}")
            return
        if full and not unsure:
            raise Unexpected(f"a post was allowed after {count} in the window")
        lines = self.rnd.randint(1, 5)
        for k in range(2, lines + 2):
            self.ask(s, " ".join(self.rnd.choices(WORDS, k=self.rnd.randint(1, 12))), f"{k:2}: ")
        if self.rnd.random() < 0.05:
            text, _ = self.ask(s, "/a")
            self.add("posts dropped")
            return
        text, _ = self.ask(s, ".")
        found = re.search(r"Message (\d+) is posted", text)
        if not found:
            raise Unexpected(f"not posted: {text!r}")
        self.top = max(self.top, int(found.group(1)))
        start, count = self.posts[user]
        now = time.monotonic()
        if count == 0 or now - start >= 3600:
            start, count = now, 0
        self.posts[user] = (start, count + 1)
        self.add("posts")

    def caller(self, ssh: bool) -> None:
        while not self.stop.is_set():
            self.stop.wait(self.rnd.uniform(self.between / 18, self.between))
            self.go.wait()
            if self.stop.is_set():
                return
            try:
                self.call(self.rnd.random() < 0.5 if self.mixed else ssh)
            except Unexpected as e:
                self.add("unexpected")
                self.note(f"UNEXPECTED {e}")
            except OSError as e:
                self.add("unexpected")
                self.note(f"UNEXPECTED {type(e).__name__}: {e}")

    # The run

    def summary(self, free: List[int]) -> str:
        with self.lock:
            counts = ", ".join(f"{k} {v}" for k, v in sorted(self.count.items()))
            hours = (time.monotonic() - self.start) / 3600
            return (f"{hours:.2f} h: {counts}; slowest answer {self.slowest:.1f} s; "
                    f"free {free[0] if free else '?'} first, {min(free) if free else '?'} least, "
                    f"{free[-1] if free else '?'} last; top message {self.top}")

    def run(self, hours: float) -> None:
        prepare(self.host)
        self.note(f"start, {hours} h, on {self.host}")
        free: List[int] = []
        with Board(self.host, MIXED if self.mixed else KEYS) as board:
            if not board.wait(f"^Port {PORT}, ", 120):
                raise RuntimeError("no start: " + board.console)
            threads = [threading.Thread(target=self.caller, args=(self.ssh and k == 1,), daemon=True)
                       for k in range(3 if self.mixed else 2)]
            for t in threads:
                t.start()
            end = self.start + hours * 3600
            report = time.monotonic() + 600
            quiet = time.monotonic() + QUIET
            while time.monotonic() < end:
                board.wait("^$a", 1)    # reads the console for a second
                lines = board.console.split("\n")
                board.console = lines[-1]
                for line in lines[:-1]:
                    found = re.match(r"^free ?(\d+)$", line)
                    if found:
                        free.append(int(found.group(1)))
                        with self.lock:
                            self.out.write(f"{time.strftime('%Y-%m-%d %H:%M:%S')}  free {free[-1]}, "
                                           f"{self.count['posts']} posts, {self.count['logins']} logins\n")
                    elif re.search(r" in \d+$|error", line, re.I):
                        self.add("errors on the board")
                        self.note(f"BOARD {line}")
                if time.monotonic() > report:
                    report += 600
                    self.note(self.summary(free))
                if self.mixed and time.monotonic() > quiet:
                    self.go.clear()
                    if not self.busy and time.monotonic() > quiet + 15 and board.wait(r"^free ?\d+$", 10):
                        free.append(int(re.findall(r"^free ?(\d+)$", board.console, re.M)[-1]))
                        with self.lock:
                            calls, posts, ssh = (self.count[k] for k in ("calls", "posts", "calls with SSH"))
                        self.note(f"nobody on: free {free[-1]}, holes {holes(board.link)}, "
                                  f"{calls} calls, {ssh} with SSH, {posts} posts")
                        quiet = time.monotonic() + QUIET
                        self.go.set()
            self.stop.set()
            self.go.set()
            for t in threads:
                t.join(8 * 60)
            board.wait("^$a", 70)       # a free line once all are gone
            for line in board.console.split("\n"):
                found = re.match(r"^free ?(\d+)$", line)
                if found:
                    free.append(int(found.group(1)))
        self.note("end, " + self.summary(free))
        self.log()

    def log(self) -> None:
        """The kinds of lines in the log file, with its size."""
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "log")
            res = sd(self.host, "get", "BBS/" + TEST_LOG, path)
            if res.returncode:
                self.note("no log file: " + res.stderr.decode())
                return
            with open(path, "rb") as f:
                data = f.read()
        kinds: Counter[str] = collections.Counter()
        for line in data.decode("latin-1").splitlines():
            # the date, the time, the channel, and the address go
            text = re.sub(r"^[\d\-: ]+\s+\d\s+[\d.]+\s+", "", line)
            kinds[re.sub(r"\d+", "n", text)] += 1
        self.note(f"the log file: {len(data)} bytes, {sum(kinds.values())} lines")
        for kind, n in kinds.most_common():
            self.note(f"  {n:6}  {kind}")


def main(argv: List[str]) -> None:
    ssh = "--ssh" in argv
    mixed = "--mixed" in argv
    argv = [a for a in argv if a not in ("--ssh", "--mixed")]
    if len(argv) < 3:
        sys.exit(__doc__)
    report = argv[3] if len(argv) > 3 else "soak.txt"
    seed = int(argv[4]) if len(argv) > 4 else 1
    Soak(argv[1], report, seed, ssh, mixed).run(float(argv[2]))


if __name__ == "__main__":
    main(sys.argv)
