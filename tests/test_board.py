#!/usr/bin/env python3
"""Run the tests of test_bbs.py on the board, with its card and its network.

Usage: tests/test_board.py HOST

HOST is the board's IP address. What runs on the board is stopped, and
src/server.bas is copied to NICE/BBS on its card, as "make put" does. The
messages are in TEST.MSG there, the log in TEST.LOG, the users in TEST.USR,
and the forums in TEST.FRM, TEST02.MSG, and so on, which are deleted at the end. Left out are the tests of a peer
that vanishes, of a full card, of no card, of a Script from another
address or with the board's sequence numbers, and of a card with another host key. Those of SSH
need a host key on the card, which stays (make hostkey). The tests of the times print
them.
"""

import os
import re
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import time
import unittest
from typing import List, Type

import test_bbs
import test_ssh
from test_bbs import LOAD, SOURCE

# test_bbs has put tools/ in the path
from board import TEST, TEST_LIST, TEST_LOG, TEST_PREFIX, TEST_SEEN, TEST_USERS, Board, sd
from bridge import BBS_PORT
from sshcall import SshSocket, host_key

TOOLS = os.path.join(os.path.dirname(SOURCE), "..", "tools")
HOST = ""
PUBLIC = ""                             # the board's host key, once a test has asked for it


def delete_files() -> None:
    """Those of the tests, which all start with TEST."""
    def names() -> List[str]:
        return re.findall(r"\bTEST\w*\.\w+", sd(HOST, "ls", "BBS").stdout.decode("latin-1"))

    for name in names():
        sd(HOST, "del", "BBS/" + name)
    if names():
        raise RuntimeError(f"still on the card: {names()}")


def get_file(name: str) -> bytes:
    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, "file")
        res = sd(HOST, "get", "BBS/" + name, path)
        if res.returncode:
            raise RuntimeError(res.stderr.decode())
        with open(path, "rb") as f:
            return f.read()


def put_file(name: str, data: bytes) -> None:
    with tempfile.NamedTemporaryFile() as f:
        f.write(data)
        f.flush()
        res = sd(HOST, "put", f.name, "BBS/" + name)
    if res.returncode:
        raise RuntimeError(res.stderr.decode())


def board_key(bbs: Board) -> str:
    """The public host key from the board itself, by a caller who goes when it has the key."""
    global PUBLIC
    if not PUBLIC:
        PUBLIC = host_key(bbs.host, bbs.ssh_port)
        time.sleep(1)
    return PUBLIC


def setUpModule() -> None:
    with Board(HOST, "DIR\r") as board:  # mounts the card, as sd needs
        if not board.wait("^Files: .*\nREADY"):
            raise RuntimeError(board.console)
    for args in (("mkdir", "BBS"), ("put", SOURCE, "BBS/SERVER.BAS")):
        res = sd(HOST, *args)
        if res.returncode:
            raise RuntimeError(res.stderr.decode())


def tearDownModule() -> None:
    delete_files()


class TestBbs(test_bbs.TestBbs):
    test_source_is_as_listed = None     # type: ignore[assignment]
    test_vanished = None                # type: ignore[assignment]

    def boot(self, keys: str) -> Board:  # type: ignore[override]
        board = Board(HOST, self.fast(keys))
        self.addCleanup(board.close)
        return board


class TestSession(test_bbs.TestSession):
    WALL = TEST
    test_gone = None                    # type: ignore[assignment]
    boot = TestBbs.boot                 # type: ignore[assignment]

    def setUp(self) -> None:
        delete_files()


class TestCallers(test_bbs.TestCallers):
    test_full_and_gone = None           # type: ignore[assignment]
    boot = TestBbs.boot                 # type: ignore[assignment]

    def setUp(self) -> None:
        delete_files()


class TestForum(test_bbs.TestForum):
    boot = TestBbs.boot                 # type: ignore[assignment]

    def setUp(self) -> None:
        delete_files()


class TestLogin(test_bbs.TestLogin):
    FILE = TEST_USERS
    boot = TestBbs.boot                 # type: ignore[assignment]

    def setUp(self) -> None:
        delete_files()

    def users(self) -> str:
        """After the server's stop. The link to the board is closed for it."""
        self.doCleanups()
        return get_file(TEST_USERS).decode("latin-1")


class TestSysop(test_bbs.TestSysop):
    FILE = TEST_LOG
    SECOND = TEST_PREFIX + "02.MSG"
    test_no_card = None                 # type: ignore[assignment]
    test_throw_out_stuck = None         # type: ignore[assignment]
    boot = TestBbs.boot                 # type: ignore[assignment]

    def setUp(self) -> None:
        delete_files()

    def host_key(self, bbs: Board) -> str:  # type: ignore[override]
        return board_key(bbs)

    def seen_file(self) -> str:
        """As log_file."""
        self.doCleanups()
        return get_file(TEST_SEEN).decode("latin-1")

    def forum_file(self) -> str:
        """As log_file."""
        self.doCleanups()
        return get_file(TEST_LIST).decode("latin-1")

    def log_file(self) -> str:
        """After the server's stop. The link to the board is closed for it."""
        self.doCleanups()
        return get_file(TEST_LOG).decode("latin-1")

    def test_time_of_round(self) -> None:
        """Prints how long a round of the main loop takes with three callers
        and the screen, the mean and the longest, in ms. T, put into the
        program, tells both, and starts afresh. At last it prints the same
        while one and two callers log in, with how long that takes them."""
        bbs = self.open("@SET NCH = 3\r@SET ITER = 300\r@START QL = TI: QS = TI: QK = 0: QM = 0\r"
                        "@ROUND QD = TI - QL: QL = TI: QK = QK + 1: IF QD > QM THEN QM = QD\r"
                        '@COMMAND IF C$ = "T" THEN PROCSEND(N, STR$((TI - QS) / QK / 1000) + " " + STR$(QM / 1000) + NL$)'
                        ": QS = TI: QK = 0: QM = 0: ENDPROC\r")
        callers = [self.login(bbs, name) for name in ("anna", "bo", "carl")]
        for k, letter in enumerate("xø", 1):
            self.post(callers[0], "long", *[letter * 78] * 19)
        print(flush=True)
        for what, line in (("nothing to do", ""), ("a page of ASCII", "r 1"), ("a page of Danish", "r 2"),
                           ("a list", "l"), ("who is on", "w"), ("the forums", "f"), ("the next new", "n")):
            time.sleep(1)               # what came before is drawn and written
            self.ask(callers[0], "t")
            for _ in range(5):
                if line:
                    self.ask(callers[1], line)
                time.sleep(0.5)
            mean, longest = self.ask(callers[0], "t").split()
            print(f"a round, {what}: {float(mean):.1f}, the longest {float(longest):.1f} ms", flush=True)
        for names in (["bo"], ["bo", "carl"]):
            for s in callers[1:]:
                s.sendall(b"q\r\n")
                self.rest(s)
                s.close()
            callers[1:] = [self.call(bbs) for _ in names]
            for s, name in zip(callers[1:], names):
                self.ask(s, name, "Password: ")
            time.sleep(1)
            self.ask(callers[0], "t")
            start = time.monotonic()
            for s in callers[1:]:
                s.sendall(test_bbs.PASSWORD.encode() + b"\r\n")
            for s in callers[1:]:
                self.assertIn("Welcome", self.until(s, "\r\n> "))
            took = time.monotonic() - start
            mean, longest = self.ask(callers[0], "t").split()
            print(f"a round, logins at once {len(names)}: {float(mean):.1f}, the longest {float(longest):.1f} ms, "
                  f"and a login {took:.2f} s", flush=True)
        self.no_errors(bbs)


class TestInternet(test_bbs.TestInternet):
    test_two_addresses = None           # type: ignore[assignment]
    test_sequence_numbers = None        # type: ignore[assignment]
    test_sessions_of_an_address = None  # type: ignore[assignment]
    test_connections_of_an_address = None  # type: ignore[assignment]
    test_table_full = None              # type: ignore[assignment]
    test_wrong_of_an_address = None     # type: ignore[assignment]
    test_registrations = None           # type: ignore[assignment]
    boot = TestBbs.boot                 # type: ignore[assignment]

    def setUp(self) -> None:
        delete_files()


class TestHostile(test_bbs.TestHostile):
    test_flood = None                   # type: ignore[assignment]
    test_flood_held = None              # type: ignore[assignment]
    test_half_open = None               # type: ignore[assignment]
    boot = TestBbs.boot                 # type: ignore[assignment]

    def setUp(self) -> None:
        delete_files()


class BoardSsh(test_ssh.Calls):
    """What the tests of SSH need of the board."""

    boot = TestBbs.boot                 # type: ignore[assignment]

    def setUp(self) -> None:
        super().setUp()
        delete_files()

    def host_key(self, bbs: Board) -> str:  # type: ignore[override]
        return board_key(bbs)


class TestSsh(BoardSsh, test_ssh.TestSsh):
    test_no_key = None                  # type: ignore[assignment]
    test_key_fails = None               # type: ignore[assignment]

    def test_time_of_handshake(self) -> None:
        """Prints as test_time_of_round does, while callers come with SSH, one
        and two at once, how long that takes them, and the rounds of pages over
        SSH, and of a caller who speaks no SSH and does not close."""
        bbs = self.open_t()
        first = self.login(bbs)
        self.post(first, "long", *["x" * 78] * 19)
        print(flush=True)

        def rounds(what: str) -> None:
            mean, longest = self.ask(first, "t").split()
            print(f"a round, {what}: {float(mean):.1f}, the longest {float(longest):.1f} ms", flush=True)

        for count in (1, 1, 2, 2):
            time.sleep(1)
            self.ask(first, "t")
            start = time.monotonic()
            callers = [SshSocket(bbs.host, bbs.ssh_port) for _ in range(count)]
            for s in callers:
                self.until(s, "Your name: ")
            took = time.monotonic() - start
            rounds(f"handshakes at once {count}, {took:.2f} s")
            for s in callers:
                s.close()
        time.sleep(1)
        s = SshSocket(bbs.host, bbs.ssh_port)
        self.until(s, "Your name: ")
        self.enter(s, "bo")
        for what, line in (("nothing to do, with a caller of SSH", ""), ("a page over SSH", "r 1")):
            time.sleep(1)
            self.ask(first, "t")
            for _ in range(5):
                if line:
                    self.ask(s, line)
                time.sleep(0.5)
            rounds(what)
        s.close()
        time.sleep(1)
        self.ask(first, "t")
        with socket.create_connection((bbs.host, bbs.ssh_port), timeout=10) as raw:
            raw.sendall(b"GET / HTTP/1.0\r\n\r\n")
            self.assertTrue(bbs.wait("no call, SSH protocol error$"), bbs.console)
            time.sleep(4)
            rounds("no SSH, and no close")
        self.assertNotRegex(bbs.console, r" in \d+$")

    def open_t(self) -> test_bbs.Bbs:
        """The BBS with T, which tells the mean and the longest round since the last T."""
        return self.start(self.SSH + "@SET ITER = 300\r"
                          "@START QL = TI: QS = TI: QK = 0: QM = 0\r"
                          "@ROUND QD = TI - QL: QL = TI: QK = QK + 1: IF QD > QM THEN QM = QD\r"
                          '@COMMAND IF C$ = "T" THEN PROCSEND(N, STR$((TI - QS) / QK / 1000) + " " + STR$(QM / 1000) + NL$)'
                          ": QS = TI: QK = 0: QM = 0: ENDPROC\rRUN\r", "^Port ")


class TestPorts(BoardSsh, test_ssh.TestPorts):
    def no_answer(self, bbs: Board, busy: bool) -> None:  # type: ignore[override]
        """The PC's TCP tries again while others of the port are on, and is
        refused when there are none."""
        error: Type[OSError] = TimeoutError if busy else ConnectionRefusedError
        with self.assertRaises(error):
            socket.create_connection((bbs.host, bbs.port), timeout=1).close()


class TestSshLimits(BoardSsh, test_ssh.TestSshLimits):
    test_faults = None                  # type: ignore[assignment]
    test_stops = None                   # type: ignore[assignment]
    test_handshakes_of_an_address = None  # type: ignore[assignment]
    test_connections_of_an_address = None  # type: ignore[assignment]
    test_not_closing = None             # type: ignore[assignment]
    test_closes_in_a_page = None        # type: ignore[assignment]


class TestBots(BoardSsh, test_ssh.TestBots):
    test_stays = None                   # type: ignore[assignment]


class TestStore(test_bbs.TestStore):
    WALL = TEST
    test_card_full = None               # type: ignore[assignment]
    test_no_card = None                 # type: ignore[assignment]

    def setUp(self) -> None:
        delete_files()

    def boot(self, keys: str, card: bool) -> Board:  # type: ignore[override]
        return Board(HOST, keys)

    def put(self, data: bytes, name: str = "") -> None:
        put_file(TEST, data)

    def wall(self) -> bytes:
        return get_file(TEST)

    def test_time_of_screen(self) -> None:
        """Prints how long the loop is held up by the whole screen, with 6
        messages, by what is drawn each second, and by a round with nothing
        to draw, in ms."""
        out = self.run_lines(
            "BN(1) = 0: FOR M = 1 TO 6: PROCPOST(1, \"BO\", \"x\"): NEXT M",
            "FOR M = 1 TO 20: PROCLOG(1, \"a line\"): NEXT M: UP(1) = 1: ST(1) = 1",
            "PROCFRAME: T = TI: PROCFRAME: PROCDRAW: T1 = TI - T",
            "RS = 1: T = TI: PROCDRAW: T2 = TI - T",
            "T = TI: PROCDRAW: T3 = TI - T",
            'PRINT: PRINT "times "; T1 / 1000; " "; T2 / 1000; " "; T3 / 1000; " "; FAIL')
        times = re.search(r"^times (\S+) (\S+) (\S+) 0$", out, re.M)
        assert times, out
        print("\nthe screen: all %s, the sessions %s, nothing %s ms" % times.groups(), end="", flush=True)

    def test_time_of_log(self) -> None:
        """Prints how long a write of one line to the log file takes, in ms."""
        for size in (0, 100, 1000, 10000):
            put_file(TEST_LOG, (b"x" * 63 + b"\n") * (size * 16))
            out = self.run_lines('PROCSAVELOG(0): PROCLOG(0, "a line")',
                                 "T = TI: PROCSAVELOG(0): T1 = TI - T",
                                 'PRINT "time "; T1 / 1000; " "; FAIL')
            took = re.search(r"^time (\S+) 0$", out, re.M)
            assert took, out
            print(f"\na line to a log of {size} KB: {took[1]} ms", end="", flush=True)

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
        for count in (10, 100, 999):          # the 1000th is the post
            self.put(b"".join(b"@1|%d|2026-12-13 14:30:00|BO|5|310|subject\n" % n + body
                              for n in range(1, count + 1)))
            out = self.run_lines(
                "T = TI: PROCSCAN: T1 = TI - T",
                "T = TI: FOR M = 1 TO 10: PROCHEAD(MTOP(FM) + 1 - M): NEXT M: T2 = (TI - T) / 10",
                "T = TI: PROCFETCH(1, MTOP(FM)): T3 = TI - T",
                'T = TI: PROCPOST(1, "BO", "subject"): T4 = TI - T',
                'PRINT "times "; T1 / 1000; " "; T2 / 1000; " "; T3 / 1000; " "; T4 / 1000; " "; FAIL')
            times = re.search(r"^times (\S+) (\S+) (\S+) (\S+) 0$", out, re.M)
            assert times, out
            print("\n%d messages: scan %s, a header %s, a message %s, a post %s ms"
                  % (count, *times.groups()), end="", flush=True)


class TestForums(test_bbs.TestForums):
    LIST, WALL, SECOND, LAST = TEST_LIST, TEST, TEST_PREFIX + "02.MSG", TEST_PREFIX + "08.MSG"
    USERS, SEEN = TEST_USERS, TEST_SEEN
    setUp = TestStore.setUp
    boot = TestStore.boot               # type: ignore[assignment]

    def put_file(self, name: str, data: bytes) -> None:
        put_file(name, data)

    def get_file(self, name: str) -> bytes:
        return get_file(name)

    def test_time_of_forums(self) -> None:
        """Prints how long the start reads 8 forums of 1000 messages, and how
        long the counts of the new ones take for all 8, at a first visit, with
        100 new in each, and with a mark at the top, in ms."""
        self.put_file(self.LIST, "".join(f"{n}|Forum {n}\n" for n in range(1, 9)).encode())
        data = b"".join(self.message(k, "subject") for k in range(1, 1001))
        for name in [self.WALL] + [f"{self.SECOND[:-6]}{n:02}.MSG" for n in range(2, 9)]:
            self.put_file(name, data)
        count = "T = TI: FOR F = 1 TO 8: C = FNNEW(1, F): NEXT F: T{} = TI - T"
        out = self.run_lines(count.format(1), "FOR F = 1 TO 8: SN%(1, F) = 1: NEXT F", count.format(2),
                             "FOR F = 1 TO 8: SN%(1, F) = 1001: NEXT F", count.format(3),
                             "T = TI: PROCFORUMS: T4 = TI - T",
                             'PRINT "times "; T1 / 1000; " "; T2 / 1000; " "; T3 / 1000; " "; T4 / 1000; " "; FAIL')
        times = re.search(r"^times (\S+) (\S+) (\S+) (\S+) 0$", out, re.M)
        assert times, out
        print("\n8 forums of 1000: counts at a first visit %s, with 100 new %s, with none %s ms, "
              "the start's read %s ms" % times.groups(), end="", flush=True)


class TestUsers(test_bbs.TestUsers):
    FILE = TEST_USERS
    test_no_card = None                 # type: ignore[assignment]
    setUp = TestStore.setUp
    boot = TestStore.boot               # type: ignore[assignment]

    def put_users(self, data: bytes) -> None:
        put_file(TEST_USERS, data)

    def users(self) -> bytes:
        return get_file(TEST_USERS)


class TestHash(test_bbs.TestHash):
    setUp = TestStore.setUp
    boot = TestStore.boot               # type: ignore[assignment]

    def test_time_of_hash(self) -> None:
        """Prints how long the start of a hash, a slice, and an iteration
        take, compiled and as lines, in ms."""
        for name, settings in (("compiled", ""), ("as lines", self.LINES)):
            out = self.run_lines(
                "T = TI: PROCSTARTHASH: T0 = TI - T",
                f'P$ = "x": T = TI: PROCHASH(1, P$, "{"0" * 32}", 101): T1 = TI - T',
                "T = TI: PROCSLICE(1): T2 = TI - T: J = KN(1): T = TI",
                "DO WHILE KN(1) > 0: PROCSLICE(1): LOOP",
                'PRINT "times "; T0 / 1000; " "; T1 / 1000; " "; T2 / 1000; " "; (TI - T) / J / 1000; " "; FAIL',
                settings=settings)
            times = re.search(r"^times (\S+) (\S+) (\S+) (\S+) 0$", out, re.M)
            assert times, out
            print("\nthe hash %s: at the server's start %.1f, a hash's start %.1f, a slice %.1f, an iteration %.2f ms"
                  % (name, *map(float, times.groups())), end="", flush=True)


class TestWatch(unittest.TestCase):
    """tools/internet.py lets go of the BBS, which runs on, and picks it up."""

    CODE = ("import sys; sys.path.insert(0, sys.argv.pop(1)); import internet; "
            "internet.FILES = True; internet.FIRST = 1; "
            "internet.MEMORY += '@SET ACON = 100\\r'; internet.main(sys.argv)")

    def setUp(self) -> None:
        delete_files()
        self.dir = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.dir)

    def watch(self, *args: str) -> "subprocess.Popen[bytes]":
        proc = subprocess.Popen([sys.executable, "-c", self.CODE, TOOLS, *args], stdout=subprocess.DEVNULL)
        self.addCleanup(proc.wait)
        self.addCleanup(proc.kill)
        return proc

    def read(self, name: str) -> str:
        path = os.path.join(self.dir, name)
        if not os.path.exists(path):
            return ""
        with open(path, encoding="utf-8") as f:
            return f.read()

    def until(self, name: str, text: str, count: int) -> None:
        end = time.monotonic() + 60
        while self.read(name).count(text) < count:
            self.assertLess(time.monotonic(), end, (text, self.read(name), self.read("alerts.txt")))
            time.sleep(0.1)

    def ask(self, s: socket.socket, line: str, end: str = "> ") -> str:
        s.sendall(line.encode() + b"\r\n")
        data = b""
        while not data.endswith(end.encode()):
            part = s.recv(4096)
            self.assertTrue(part, data)
            data += part
        return data.decode("latin-1")

    def test_let_go(self) -> None:
        """A caller stays on over a kill -TERM, a kill -9, and the times with
        no watcher, and the log on the card has it all."""
        proc = self.watch(HOST, "1", self.dir)
        self.until("probe.txt", "SSH ok, ", 1)
        s = socket.create_connection((HOST, BBS_PORT), timeout=20)
        self.addCleanup(s.close)
        self.ask(s, "anna", "(Y/N)? ")
        self.ask(s, "y", "Password: ")
        self.ask(s, "secret words", "Again: ")
        self.assertIn("Welcome, ANNA.", self.ask(s, "secret words"))
        for k, sig in enumerate((signal.SIGTERM, signal.SIGKILL), 1):
            proc.send_signal(sig)
            proc.wait(20)
            longest = 0.0
            for _ in range(100):            # for 10 s, longer than the link's tries
                start = time.monotonic()
                self.assertIn("ANNA", self.ask(s, "w"))
                longest = max(longest, time.monotonic() - start)
                time.sleep(0.1)
            print(f"\nthe longest answer after {sig.name}: {longest:.2f} s", end="", flush=True)
            self.assertLess(longest, 2)
            self.ask(s, "p", "Subject: ")   # a line of the log with no watcher
            self.ask(s, f"alone {k}", " 1: ")
            self.ask(s, "text", " 2: ")
            self.assertIn(f"Message {k} is posted.", self.ask(s, "."))
            proc = self.watch("--pick-up", HOST, "1", self.dir)
            self.until("probe.txt", "SSH ok, ", k + 1)
            self.ask(s, "r 1")
            self.until("console.txt", "read message 1", k)
        self.assertEqual(self.read("alerts.txt").count("let go, and the BBS runs on"), 1)
        proc.terminate()
        proc.wait(20)
        self.ask(s, "q", "Goodbye, ANNA.\r\n")
        self.assertEqual(self.watch("--pick-up", HOST, "0", self.dir).wait(90), 0)
        log = self.read("BBS.LOG")
        for text, count in (("started, V", 1), ("logged in as PROBE", 5), ("connected with SSH", 3), ("stopped the server", 1),
                            ("ANNA", 1), ("posted message", 2), ("read message 1", 2)):
            self.assertGreaterEqual(log.count(text), count, (text, log))
        self.assertEqual(log.count("started, V"), 1, log)
        self.assertEqual(self.read("probe.txt").count("telnet ok, "), 3)
        self.assertNotIn("FAILED", self.read("probe.txt"))
        with self.assertRaises(OSError):
            socket.create_connection((HOST, BBS_PORT), timeout=2).close()


def main(argv: List[str]) -> None:
    global HOST
    if len(argv) < 2:
        sys.exit(__doc__)
    HOST = argv.pop(1)
    unittest.main(argv=argv)


if __name__ == "__main__":
    main(sys.argv)
