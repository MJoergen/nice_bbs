#!/usr/bin/env python3
"""Corner cases of the BBS on the board, or in niceemu, one after the other,
each with its own check (V0.6, after step 5's day-long run).

Usage: tools/corners.py [--ssh] HOST|emu [REPORT] [ROUNDS]

The day-long run of tools/soak.py looks for slow problems with two callers
at most. This looks for what it does not reach: three callers at once, so
that channel 3 is used, a fourth that finds the board full, callers who hang
up or reset at the same moment, the same user twice, a caller who does not
read, input a byte at a time with telnet's commands in it, lines and bodies
that are too long, a post that is cut off, the timeouts of several callers
at once, a reset while the board sends, and a flood of connections. Then,
with the board's own limits of an address, its sessions and its connections
in a minute.

The words free are read after each case, once no caller is on, and the
console is watched for an error that BASIC trapped. Each case and its
result go to REPORT. A call that gets no answer after callers hung up at the
same moment may be NiceMonMEGA65 #243, two channels with one handle: it is
counted, and the case waits for the board to recover. ROUNDS (default 10)
is how often the cases of three callers repeat. emu runs it in niceemu, on a
copy of build/card.img. With --ssh the callers come over SSH, each with
OpenSSH's ssh, but for those of the flood, who send nothing.
"""

import os
import re
import shutil
import socket
import struct
import sys
import tempfile
import threading
import time
from typing import Callable, List, Optional, Tuple, Union

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from board import Board  # noqa: E402
from bridge import BBS_PORT, LOAD, Bbs  # noqa: E402
from soak import plain, prepare  # noqa: E402
from sshcall import SshSocket  # noqa: E402

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PROMPT = "\r\n> "
PASSWORD = "corners of the board"
RESET = "a close with no text"           # what a caller of SSH over a limit gets
ANSWER = 30                             # the seconds that an answer may take
# The words free every 10 s while no caller is on, with those of the log's
# latest lines, whose length depends on what happened
MEMORY = ('@START TQ = 0\r'
          '@ROUND IF TI > TQ AND UP(1) + UP(2) + UP(3) = 0 THEN TQ = TI + 1E7: M9 = FRE(0): '
          'FOR K9 = 0 TO LGN - 1: M9 += LEN(LG$(K9)): NEXT K9: PRINT "free"; M9\r')
# Phase 1: three sessions of an address, and no limit of its connections
OPEN = "@SET AREG = 100: ASES = 3: ACON = 1000: UPOST = 1000: LOGIN = 10: IDLE = 1\r"
# One more of SSH, as the caller over ASES gets no text there, and one who finds the board full does
OPEN_SSH = OPEN.replace("ASES = 3", "ASES = 4")
# Phase 2: the board's own limits of an address, ASES = 2 and ACON = 6
OWN = "@SET AREG = 100: UPOST = 1000\r"
IAC = b"\xff\xfb\x18\xff\xfd\x01\xff\xfa\x18\x00VT100\xff\xf0"  # WILL TTYPE, DO ECHO, a subnegotiation

Target = Union[Board, Bbs]


class Unexpected(Exception):
    pass


class Stalled(Unexpected):
    """No answer to a caller: #243, maybe."""


class Caller:
    """One connection, which reads up to what it waits for."""

    def __init__(self, target: Target, rcvbuf: int = 0, nodelay: bool = False, ssh: bool = False) -> None:
        self.data = b""
        self.slowest = 0.0
        if ssh:
            self.s: socket.socket = SshSocket(target.host, target.ssh_port, rcvbuf, ANSWER)
            return
        self.s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        if rcvbuf:
            self.s.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, rcvbuf)
        if nodelay:
            self.s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        self.s.settimeout(ANSWER)
        self.s.connect((target.host, target.port))

    def until(self, *ends: str, seconds: float = ANSWER) -> Tuple[str, str]:
        """The text up to one of ends, and which, or '' when the board
        closed. What came after it stays for the next."""
        start = time.monotonic()
        self.s.settimeout(seconds)
        while True:
            text = plain(self.data)
            for end in ends:
                k = text.find(end)
                if k >= 0:
                    self.slowest = max(self.slowest, time.monotonic() - start)
                    self.data = text[k + len(end):].encode("utf-8")
                    return text[:k], end
            try:
                part = self.s.recv(65536)
            except socket.timeout:
                raise Stalled(f"no answer in {seconds:.0f} s after: {text[-200:]!r}")
            except ConnectionResetError:
                part = b""
            if not part:
                self.data = b""
                return text, ""
            self.data += part

    def send(self, line: str) -> None:
        self.s.sendall(line.encode("utf-8") + b"\r\n")

    def ask(self, line: str, *ends: str) -> Tuple[str, str]:
        self.send(line)
        text, end = self.until(*(ends or (PROMPT,)))
        if not end:
            raise Unexpected(f"closed after {line!r}: {text[-200:]!r}")
        return text, end

    def banner(self) -> str:
        """'' when the name is asked, else what the board said before it closed."""
        text, end = self.until("Your name: ")
        return "" if end else text or RESET

    def login(self, user: str) -> None:
        refused = self.banner()
        if refused:
            raise Unexpected(f"refused: {refused.strip()!r}")
        text, end = self.ask(user, "Password: ", "(Y/N)? ")
        if end == "(Y/N)? ":
            self.ask("y", "Password: ")
            self.ask(PASSWORD, "Again: ")
        text, end = self.ask(PASSWORD)
        if f"Welcome, {user.upper()}. " not in text:
            raise Unexpected(f"no welcome for {user}: {text[-200:]!r}")

    def post(self, subject: str, lines: List[str]) -> int:
        self.ask("p", "Subject: ")
        self.ask(subject, " 1: ")
        for k, line in enumerate(lines):
            self.ask(line, f"{k + 2:2}: ", ". or /A: ")
        text, _ = self.ask(".")
        found = re.search(r"Message (\d+) is posted", text)
        if not found:
            raise Unexpected(f"not posted: {text[-200:]!r}")
        return int(found.group(1))

    def quit(self) -> None:
        self.send("q")
        text, end = self.until("\0\0")  # up to the close
        if "Goodbye" not in text:
            raise Unexpected(f"no goodbye: {text[-200:]!r}")
        self.s.close()

    def hangup(self) -> None:
        self.s.close()

    def reset(self) -> None:
        """A close with a RST, as a caller whose machine went away."""
        if isinstance(self.s, SshSocket):
            self.s.reset()
            return
        self.s.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
        self.s.close()


class Corners:
    def __init__(self, where: str, report: str, rounds: int, ssh: bool) -> None:
        self.where = where
        self.ssh = ssh
        self.rounds = rounds
        self.out = open(report, "a", encoding="utf-8")
        self.target: Optional[Target] = None
        self.frees: List[Tuple[str, int]] = []
        self.failed = 0
        self.stalls = 0
        self.seen = 0                   # the console's lines looked at for errors
        self.lock = threading.Lock()

    def note(self, line: str) -> None:
        with self.lock:
            stamp = time.strftime("%Y-%m-%d %H:%M:%S")
            self.out.write(f"{stamp}  {line}\n")
            self.out.flush()
            print(f"{stamp}  {line}", flush=True)

    # The board

    def start(self, settings: str) -> Target:
        keys = LOAD + MEMORY + settings + "RUN\r"
        if self.where == "emu":
            self.card = os.path.join(tempfile.mkdtemp(), "card.img")
            shutil.copy(os.path.join(REPO, "build", "card.img"), self.card)
            target: Target = Bbs(self.card, keys=keys.replace("RUN\r", "@SET ITER = 1\rRUN\r"))
        else:
            target = Board(self.where, keys)
        if not target.wait(f"^Port {BBS_PORT}, ", 120):
            raise RuntimeError("no start: " + target.console[-2000:])
        self.seen = 0
        return target

    def free(self) -> int:
        """The words free from a line printed after now, once all are gone."""
        t = self.target
        assert t is not None
        n = len(re.findall(r"^free ?\d+$", t.console, re.M))
        if not t.wait(r"^free ?\d+$", 600, count=n + 2):
            raise Unexpected("no free line: a caller stays on")
        return int(re.findall(r"^free ?(\d+)$", t.console, re.M)[-1])

    def errors(self) -> List[str]:
        """The board's lines since the last look that tell of an error."""
        t = self.target
        assert t is not None
        lines = t.console.split("\n")
        new, self.seen = lines[self.seen:-1], len(lines) - 1
        # "lost, error" is the log's line of a caller who reset
        return [line for line in new
                if re.search(r" in \d+$|error|Too many errors", line, re.I) and "lost, error" not in line]

    def dial(self, rcvbuf: int = 0, nodelay: bool = False) -> Caller:
        assert self.target is not None
        return Caller(self.target, rcvbuf, nodelay, self.ssh)

    def call(self, user: str, tries: int = 20, rcvbuf: int = 0) -> Caller:
        """A caller logged in as user. A channel may not listen yet after a
        close, so a caller whom the board turns away as full tries again."""
        for _ in range(tries):
            c = self.dial(rcvbuf)
            refused = c.banner()
            if not refused:
                text, end = c.ask(user, "Password: ", "(Y/N)? ")
                if end == "(Y/N)? ":
                    c.ask("y", "Password: ")
                    c.ask(PASSWORD, "Again: ")
                text, end = c.ask(PASSWORD)
                if f"Welcome, {user.upper()}. " not in text:
                    raise Unexpected(f"no welcome for {user}: {text[-200:]!r}")
                return c
            c.hangup()
            if "The board is full" not in refused:
                raise Unexpected(f"refused: {refused.strip()!r}")
            time.sleep(0.5)
        raise Unexpected(f"the board stayed full for {user}")

    def case(self, name: str, run: Callable[[], str]) -> None:
        start = time.monotonic()
        try:
            what = run()
            result = "ok" + (f", {what}" if what else "")
        except Unexpected as e:
            self.failed += 1
            result = f"FAILED: {e}"
        except OSError as e:
            self.failed += 1
            result = f"FAILED: {type(e).__name__}: {e}"
        try:
            free = self.free()
            self.frees.append((name, free))
            result += f"; free {free}"
        except Unexpected as e:
            self.failed += 1
            result += f"; FAILED: {e}"
        for line in self.errors():
            self.failed += 1
            result += f"; BOARD {line}"
        self.note(f"{name}: {result} ({time.monotonic() - start:.0f} s)")

    # The cases, each a str for the report, or an Unexpected

    def three(self) -> str:
        """Three callers on at once, who post, list, and quit, in rounds;
        channel 3 has a caller in the log."""
        t = self.target
        assert t is not None
        mark = len(t.console)
        slowest = 0.0
        for r in range(self.rounds):
            callers = [self.call(f"corner {k}") for k in range(1, 4)]
            for k, c in enumerate(callers):
                c.post(f"round {r} of three", [f"from caller {k + 1}", "æøå ÆØÅ é ü"])
                c.ask("l")
            for c in callers:
                slowest = max(slowest, c.slowest)
                c.quit()
        # The board's console comes in only while the target waits
        third = r"^\d\d:\d\d:\d\d\s+3\s"
        if not t.wait(third, 5, len(re.findall(third, t.console[:mark], re.M)) + 1):
            raise Unexpected("no caller on channel 3")
        return f"{self.rounds} rounds, slowest answer {slowest:.1f} s"

    def full(self) -> str:
        """A fourth caller finds the board full, and gets on once one quits."""
        assert self.target is not None
        callers = [self.call(f"corner {k}") for k in range(1, 4)]
        fourth = self.dial()
        refused = fourth.banner()
        fourth.hangup()
        if "The board is full" not in refused:
            raise Unexpected(f"a fourth caller got: {refused!r}")
        callers.pop(0).quit()
        callers.append(self.call("corner 4"))
        for c in callers:
            c.quit()
        return ""

    def together(self) -> str:
        """Three callers hang up at the same moment, or reset, in rounds, and
        three call at once again. A caller with no answer may be #243."""
        stalls = 0
        recovered: List[float] = []
        for r in range(2 * self.rounds):
            callers = [self.call(f"corner {k}") for k in range(1, 4)]
            for c in callers:
                c.reset() if r % 2 else c.hangup()
            again: List[Caller] = []
            try:
                for k in range(4, 7):
                    again.append(self.call(f"corner {k}"))
                for c in again:
                    c.ask("?")
                for c in again:
                    c.quit()
            except Stalled as e:
                for c in again:
                    c.hangup()
                stalls += 1
                self.note(f"  together, round {r}: STALLED (#243?): {e}")
                start = time.monotonic()
                self.free()             # the board is on its own again
                recovered.append(time.monotonic() - start)
        self.stalls += stalls
        if stalls:
            return (f"{2 * self.rounds} rounds, {stalls} STALLED (#243?), "
                    f"free again after {max(recovered):.0f} s at most")
        return f"{2 * self.rounds} rounds"

    def same_user(self) -> str:
        """The same user twice: the first call ends."""
        first = self.call("corner 1")
        second = self.call("corner 1")
        text, end = first.until("\0\0")
        if "You logged in from elsewhere" not in text:
            raise Unexpected(f"the first call got: {text[-200:]!r}")
        second.ask("?")
        second.quit()
        return ""

    def slow_reader(self) -> str:
        """A caller who asks for much and does not read: another one's answers
        are as quick, and the first gets every answer once it reads."""
        slow = self.call("corner 1", rcvbuf=2048)
        asked = 20
        for k in range(asked):
            slow.send("l" if k % 2 else "r 1")
        if isinstance(slow.s, SshSocket):
            time.sleep(0.5)             # until ssh has sent them
            slow.s.pause()
        quick = self.call("corner 2")
        quick.slowest = 0               # the login's hash does not count
        for _ in range(10):
            quick.ask("?")
            quick.ask("l")
        if quick.slowest > 5:
            raise Unexpected(f"an answer to the other caller took {quick.slowest:.1f} s")
        if isinstance(slow.s, SshSocket):
            slow.s.resume()
        for k in range(asked):
            slow.until(PROMPT, seconds=120)
        slow.quit()
        quick.quit()
        return f"the other caller's slowest answer {quick.slowest:.1f} s"

    def bytewise(self) -> str:
        """A byte at a time, with telnet's commands, and CR NUL as a line's end:
        the post reads back as it was sent."""
        assert self.target is not None
        c = self.dial(nodelay=True)
        if c.banner():
            raise Unexpected("refused")
        subject = "bytes æøå é"
        body = "one at a time, ÆØÅ ü ß"

        def slowly(text: str, end: bytes = b"\r\n") -> None:
            data = text.encode("utf-8") + end
            for k in range(len(data)):
                c.s.sendall(data[k:k + 1])
                if k == 2 and not self.ssh:
                    c.s.sendall(IAC)
                time.sleep(0.02)

        slowly("corner 1", b"\r\0")
        text, end = c.until("Password: ", "(Y/N)? ")
        if end == "(Y/N)? ":
            c.ask("y", "Password: ")
            c.ask(PASSWORD, "Again: ")
        slowly(PASSWORD)
        c.until(PROMPT)
        slowly("p")
        c.until("Subject: ")
        slowly(subject, b"\r\0")
        c.until(" 1: ")
        slowly(body)
        c.until(" 2: ")
        slowly(".")
        text, _ = c.until(PROMPT)
        found = re.search(r"Message (\d+) is posted", text)
        if not found:
            raise Unexpected(f"not posted: {text[-200:]!r}")
        text, _ = c.ask(f"r {found.group(1)}")
        if subject not in text or body not in text:
            raise Unexpected(f"read back as: {text[-300:]!r}")
        c.quit()
        return ""

    def long_lines(self) -> str:
        """A command of 300 characters, a body line of 200, and a body of more
        lines than BMAX: the line is cut at LMAX, and the BMAX-th line posts it."""
        c = self.call("corner 1")
        c.ask("x" * 300)
        c.ask("p", "Subject: ")
        c.ask("long " * 40, " 1: ")
        _, end = c.ask("y" * 200, " 2: ")
        k = 1
        while end != PROMPT:
            k += 1
            text, end = c.ask(f"line {k}", f"{k + 1:2}: ", PROMPT)
            if k > 30:
                raise Unexpected("no end of the body")
        if k != 20:
            raise Unexpected(f"posted after {k} lines, not BMAX's 20")
        found = re.search(r"Message (\d+) is posted", text)
        if not found:
            raise Unexpected(f"not posted: {text[-200:]!r}")
        text, _ = c.ask(f"r {found.group(1)}")
        longest = max(len(run) for run in re.findall("y+", text))
        if longest != 78:
            raise Unexpected(f"a line of {longest} read back, not of LMAX")
        c.quit()
        return f"a body of {k} lines"

    def cut_post(self) -> str:
        """A post cut off by a hang-up, and by a reset: no message is made."""
        first = self.call("corner 2")
        before = first.post("before", ["a line"])
        first.quit()
        for how in ("hang up", "reset"):
            c = self.call("corner 1")
            c.ask("p", "Subject: ")
            c.ask("cut off", " 1: ")
            c.ask("a line", " 2: ")
            c.reset() if how == "reset" else c.hangup()
        after = self.call("corner 2")
        number = after.post("after", ["a line"])
        after.quit()
        if number != before + 1:
            raise Unexpected(f"message {number} after {before}")
        return ""

    def timeouts(self) -> str:
        """Three who never log in, and then three who are idle, at once: all
        are logged off, LOGIN and IDLE are 10 s and 1 minute."""
        assert self.target is not None
        callers = [self.dial() for _ in range(3)]
        for c in callers:
            if c.banner():
                raise Unexpected("refused")
        for c in callers:
            text, _ = c.until("\0\0", seconds=60)
            if "did not log in in time" not in text:
                raise Unexpected(f"not logged off: {text[-200:]!r}")
        callers = [self.call(f"corner {k}") for k in range(1, 4)]
        for c in callers:
            text, _ = c.until("\0\0", seconds=150)
            if "idle for too long" not in text:
                raise Unexpected(f"not logged off when idle: {text[-200:]!r}")
        return ""

    def reset_sending(self) -> str:
        """A reset while the board sends a list, on three channels at once."""
        for _ in range(self.rounds):
            callers = [self.call(f"corner {k}") for k in range(1, 4)]
            for c in callers:
                c.send("l")
                c.send("r 1")
            for c in callers:
                c.reset()
        c = self.call("corner 1")
        c.ask("?")
        c.quit()
        return f"{self.rounds} rounds"

    def flood(self) -> str:
        """100 connections that close at once, or reset, as fast as they come:
        a caller gets on after them."""
        assert self.target is not None
        port = self.target.ssh_port if self.ssh else self.target.port
        for k in range(100):
            try:
                s = socket.create_connection((self.target.host, port), timeout=ANSWER)
                if k % 2:
                    s.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
                s.close()
            except OSError:
                pass                    # NiceMon drops a SYN that finds no channel
        start = time.monotonic()
        while True:
            try:
                c = self.call("corner 1")
                break
            except (Unexpected, OSError):
                if time.monotonic() - start > 120:
                    raise Unexpected("no caller got on in 2 minutes")
                time.sleep(1)
        c.quit()
        return f"a caller got on after {time.monotonic() - start:.0f} s"

    def sessions(self) -> str:
        """With ASES = 2: a third caller of the address is turned away."""
        assert self.target is not None
        callers = [self.call(f"corner {k}") for k in range(1, 3)]
        third = self.dial()
        refused = third.banner()
        third.hangup()
        if (RESET if self.ssh else "callers from your address already") not in refused:
            raise Unexpected(f"a third caller got: {refused!r}")
        for c in callers:
            c.quit()
        return ""

    def connections(self) -> str:
        """With ACON = 6: the seventh connection in a minute is turned away,
        and a minute later one gets on."""
        assert self.target is not None
        time.sleep(61)                  # the minute of the calls before
        for k in range(6):
            c = self.dial()
            refused = c.banner()
            c.hangup()
            if refused:
                raise Unexpected(f"connection {k + 1} got: {refused!r}")
            time.sleep(1)
        c = self.dial()
        refused = c.banner()
        c.hangup()
        if (RESET if self.ssh else "Too many connections") not in refused:
            raise Unexpected(f"the seventh connection got: {refused!r}")
        time.sleep(61)
        self.call("corner 1").quit()
        return ""

    # The run

    def run(self) -> None:
        if self.where != "emu":
            prepare(self.where)
        self.note(f"start, on {self.where}, {self.rounds} rounds" + (", with SSH" if self.ssh else ""))
        cases = [("three at once", self.three), ("full", self.full),
                 ("hang up together", self.together), ("same user", self.same_user),
                 ("slow reader", self.slow_reader), ("a byte at a time", self.bytewise),
                 ("long lines", self.long_lines), ("cut post", self.cut_post),
                 ("timeouts", self.timeouts), ("reset while sending", self.reset_sending),
                 ("flood", self.flood), ("three at once, again", self.three)]
        for settings, phase in ((OPEN_SSH if self.ssh else OPEN, cases), (OWN, [("sessions", self.sessions),
                                                      ("connections", self.connections)])):
            with self.start(settings) as self.target:
                self.frees.append(("start", self.free()))
                for name, run in phase:
                    self.case(name, run)
        first = [f for name, f in self.frees if name == "three at once"]
        last = [f for name, f in self.frees if name == "three at once, again"]
        drift = f", three at once {first[0]} then {last[0]}" if first and last else ""
        self.note(f"end: {self.failed} failed, {self.stalls} stalled (#243?){drift}; "
                  f"free {min(f for _, f in self.frees)} to {max(f for _, f in self.frees)}")


def main(argv: List[str]) -> None:
    ssh = "--ssh" in argv
    argv = [a for a in argv if a != "--ssh"]
    if len(argv) < 2:
        sys.exit(__doc__)
    report = argv[2] if len(argv) > 2 else "corners.txt"
    rounds = int(argv[3]) if len(argv) > 3 else 10
    Corners(argv[1], report, rounds, ssh).run()


if __name__ == "__main__":
    main(sys.argv)
