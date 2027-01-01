#!/usr/bin/env python3
"""Call the BBS with OpenSSH's ssh, through tools/bridge.py.

Usage: tests/test_ssh.py CARD

CARD has a host key, as "make card" makes it.
"""

import os
import pty
import random
import re
import select
import shutil
import signal
import socket
import struct
import subprocess
import sys
import tempfile
import time
import unittest
from typing import Any, List, Sequence, Union

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))
from bridge import NICEMON, REPO, ROM, SSH_PORT, WINDOWED, Bbs, LinkedBbs  # noqa: E402
from lib import sshpeer  # noqa: E402
from lib.tcppeer import Conn  # noqa: E402
import test_bbs  # noqa: E402
from test_bbs import BANNER, FULL, LOAD, ONE, PASSWORD, START, WARN, part  # noqa: E402

CARD = ""
KEY = "::NICE/SSH/HOSTKEY"
# Greets a caller of each port, and sends back what comes up to a Q
ECHO = [
    "10 PRINT SSHKEY$: TCP LISTEN#1, 2323: TCP LISTEN#2, 2222, SSH: DIM U(2): PRINT \"READY \"; \"NOW\"",
    "20 DO: FOR N = 1 TO 2: S = TCPSTATE(N)",
    "30 IF S = 2 AND U(N) = 0 THEN U(N) = 1: TCP SEND#N, \"Hello \" + TCPUSER$(N) + \".\"",
    "40 A$ = TCP$(N): TCP SEND#N, A$: IF RIGHT$(A$, 1) = \"Q\" THEN TCP CLOSE#N: U(N) = 2",
    "50 NEXT N: LOOP UNTIL U(1) = 2 AND U(2) = 2",
    "60 PRINT \"BOTH \"; \"DONE\"",
]


def public_key(card: str, tmp: str) -> str:
    """The public key of the card's host key: its type, and the key."""
    path = os.path.join(tmp, "hostkey")
    data = subprocess.run(["mtype", "-i", card, KEY], check=True, capture_output=True).stdout
    with open(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "wb") as f:
        f.write(data)
    out = subprocess.run(["ssh-keygen", "-y", "-f", path], check=True, capture_output=True, text=True).stdout
    return " ".join(out.split()[:2])


def fingerprint(public: str) -> str:
    return subprocess.run(["ssh-keygen", "-l", "-f", "-"], input=public + "\n", check=True,
                          capture_output=True, text=True).stdout.split()[1]


class Ssh:
    """ssh in a terminal of its own, which knows the host by the key public."""

    def __init__(self, port: int, public: str, tmp: str, user: str = "anna", *options: str,
                 host: str = "127.0.0.1") -> None:
        known = os.path.join(tmp, f"known{time.monotonic_ns()}")
        with open(known, "w") as f:
            f.write(f"[{host}]:{port} {public}\n")
        self.master, slave = pty.openpty()
        settings = ["StrictHostKeyChecking=yes", f"UserKnownHostsFile={known}", "GlobalKnownHostsFile=/dev/null",
                    "IdentitiesOnly=yes", "IdentityFile=/dev/null", *options]
        self.process = subprocess.Popen(
            ["ssh", "-F", "/dev/null", "-p", str(port), *(x for s in settings for x in ("-o", s)), f"{user}@{host}"],
            stdin=slave, stdout=slave, stderr=slave, start_new_session=True)
        os.close(slave)
        self.out = b""                  # all that the terminal got
        self.seen = 0                   # and the bytes of it that until has given

    def type(self, text: Union[str, bytes]) -> None:
        os.write(self.master, text if isinstance(text, bytes) else text.encode())

    def ask(self, line: str, prompt: str = "\r\n> ") -> str:
        """The answer to line, with its echo, up to the prompt, which is left out."""
        self.type(line + "\r")
        answer = self.until(prompt)
        assert answer.endswith(prompt), answer
        return answer[:-len(prompt)]

    def until(self, text: str, seconds: float = 30) -> str:
        """What the terminal gets up to text, which is part of it, or all
        there is when text does not come."""
        end = time.monotonic() + seconds
        while (at := self.out.find(text.encode(), self.seen)) < 0 and time.monotonic() < end:
            if select.select([self.master], [], [], 0.1)[0]:
                try:
                    self.out += os.read(self.master, 4096)
                except OSError:         # ssh has ended
                    break
        at = self.out.find(text.encode(), self.seen) if at < 0 else at
        start, self.seen = self.seen, len(self.out) if at < 0 else at + len(text.encode())
        return self.out[start:self.seen].decode(errors="replace")

    def status(self, seconds: float = 20) -> int:
        """That of ssh, once it has ended."""
        return self.process.wait(seconds)

    def close_now(self) -> None:
        """ssh is killed, as when its window is closed."""
        self.process.send_signal(signal.SIGKILL)
        self.process.wait()

    def close(self) -> None:
        if self.process.poll() is None:
            self.process.kill()
        self.process.wait()
        os.close(self.master)


class Calls(test_bbs.Server):
    """Starts the BBS, and calls it with ssh."""

    # The state that the loop saw, and the port, of each channel, 1 for SPORT, in a line when one changes
    WATCH = ('@SET WA$ = ""\r@ROUND A$ = "": FOR N = 1 TO NF: A$ += " " + STR$(SV(N)) + "/" + STR$(LI(N)): NEXT N\r'
             '@ROUND IF A$ <> WA$ THEN WA$ = A$: PRINT "now"; A$\r')

    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = tmp.name
        self.public = ""

    def ssh(self, bbs: Bbs, user: str = "anna", *options: str) -> Ssh:
        self.public = self.public or self.host_key(bbs)
        ssh = Ssh(bbs.ssh_port, self.public, self.tmp, user, *options, host=bbs.host)
        self.addCleanup(ssh.close)
        return ssh

    def ssh_login(self, bbs: Bbs, user: str = "anna") -> Ssh:
        """Logs in, or registers first."""
        s = self.ssh(bbs, user)
        text, end = "", time.monotonic() + 30
        while not text.endswith(("\r\nPassword: ", "(Y/N)? ")):
            self.assertLess(time.monotonic(), end, text)
            text += s.until("\0", 0.05)     # what there is
        if text.endswith("(Y/N)? "):
            s.ask("y", "\r\nPassword: ")
            s.ask(PASSWORD, "\r\nAgain: ")
        self.assertIn(f"Welcome, {user.upper()}. ", s.ask(PASSWORD))
        return s

    def leave(self, s: Union[Ssh, socket.socket]) -> None:
        if isinstance(s, Ssh):
            s.type("q\r")
            self.assertIn("Goodbye, ", s.until("closed."))
            self.assertEqual(s.status(), 0)
        else:
            self.assertIn("Goodbye, ", self.ask(s, "q", ".\r\n"))
            s.close()

    def listens(self, bbs: Bbs, *channels: str) -> None:
        """Waits for the channels to be as told, 5/1 for one that listens on SPORT."""
        end = time.monotonic() + 10
        while (now := re.findall(r"^now (.*)$", bbs.console, re.M)[-1:]) != [" ".join(channels)]:
            self.assertLess(time.monotonic(), end, (channels, now, bbs.console))
            bbs.wait("^$a", 0.05)       # which reads the board's console meanwhile


class TestSsh(Calls):
    """A call with SSH alone, and what goes wrong with it."""

    SSH = LOAD + "@SET SPORT = 2222\r"
    HELLO = BANNER.decode("latin-1").split("\r\n", 1)[1].replace(WARN.decode(), "")[:-len("Your name: ")]
    NAME = "Your name: "

    def start_ssh(self, settings: str = "") -> Bbs:
        return self.start(self.SSH + settings + "RUN\r", "^Port 2323, SSH 2222, ")

    def test_session(self) -> None:
        """Register, post, and quit, and log in again. The terminal shows what is
        typed, but no password, and nothing of telnet."""
        bbs = self.start_ssh()
        key = fingerprint(self.host_key(bbs))
        self.assertIn(f"\nthe SSH host key is SHA256:\n{key[7:]}\n", bbs.console)
        s = self.ssh(bbs)
        self.assertTrue(bbs.wait("  1  \\S+ +connected with SSH$"), bbs.console)
        self.assertEqual(s.until("(Y/N)? "), "\r\n" + self.HELLO
                         + "There is no user ANNA. Register this name (Y/N)? ")
        self.assertEqual(s.ask("y", "Password: "),
                         "y\r\nChoose a password of 8 to 64 characters. /A drops the registration.\r\n")
        self.assertEqual(s.ask(PASSWORD, "Again: "), "\r\n")
        self.assertEqual(s.ask(PASSWORD), "\r\nWelcome, ANNA. There are 0 messages. Type ? for help.\r\n")
        s.ask("p", "Subject: ")
        self.assertEqual(s.ask("Blåbærgrød", " 1: "), "Blåbærgrød\r\nUp to 20 lines. A line with only . ends the message, /A drops it.\r\n")
        s.type("øx\x7f\x7fæ\r")
        self.assertEqual(s.until(" 2: "), "øx\b \b\b \bæ\r\n 2: ")
        self.assertEqual(s.ask("."), ".\r\nMessage 1 is posted.\r\n")
        s.type(b"\xff\xfd\x01\xff\xfd\x06")   # which telnet would answer
        self.assertRegex(s.ask("r 1"), r"^r 1\r\nMessage 1, by ANNA, .*\r\nSubject: Blåbærgrød\r\n\r\næ\r\n$")
        s.type("q\r")
        self.assertIn("q\r\nGoodbye, ANNA.\r\n", s.until("closed."))
        self.assertEqual(s.status(), 0)
        self.assertNotIn(PASSWORD.encode(), s.out)
        self.assertNotIn(b"\xff", s.out)
        s = self.ssh(bbs)
        self.assertEqual(s.until("Password: "), "\r\n" + self.HELLO + "Password: ")
        self.assertIn("Welcome, ANNA. There is 1 message.", s.ask(PASSWORD))
        self.assertNotRegex(bbs.console, r" in \d+$")

    def test_names(self) -> None:
        """The name of ssh is the first answer, if it can be a name."""
        bbs = self.start_ssh()
        for user, answer in (("søren", "There is no user SØREN. Register this name (Y/N)? "),
                             ("a,b", self.NAME), ("x" * 17, self.NAME), ("@", self.NAME), (" ", self.NAME)):
            with self.subTest(user=user):
                s = self.ssh(bbs, user)
                self.assertEqual(s.until(answer[-6:]), "\r\n" + self.HELLO + answer)
                if user == "søren":
                    s.ask("n", self.NAME)
                self.assertIn("There is no user BO. ", s.ask("bo", "(Y/N)? "))
                s.close_now()
        s = self.ssh(bbs, "root")
        self.assertRegex(s.until(self.NAME), "There is no user ROOT, .*\r\n" + self.NAME + "$")

    def card_with(self, passphrase: str) -> str:
        """A card whose key has the passphrase, or with no key for ""."""
        card = shutil.copy(CARD, self.tmp)
        subprocess.run(["mdel", "-i", card, KEY], check=True)
        if passphrase:
            path = os.path.join(self.tmp, "locked")
            subprocess.run(["ssh-keygen", "-q", "-t", "ed25519", "-N", passphrase, "-f", path], check=True)
            subprocess.run(["mcopy", "-i", card, path, KEY], check=True)
        return card

    def test_no_key(self) -> None:
        """Telnet alone, for a card with no key, or with one that has a passphrase."""
        for passphrase in ("", "secret"):
            with self.subTest(passphrase=passphrase):
                bbs = Bbs(self.card_with(passphrase), keys=self.fast(self.SSH + "RUN\r"))
                self.addCleanup(bbs.close)
                self.assertTrue(bbs.wait("^Port 2323, Q stops", START), bbs.console)
                self.assertIn("\nno SSH: No SSH host key\n", bbs.console)
                self.login(bbs)
                self.assertNotRegex(bbs.console, r" in \d+$")
                bbs.close()
        bbs = Bbs(self.card_with(""), keys=self.fast(LOAD + "@SET PORT = 0: SPORT = 2222\rRUN\r"))
        self.addCleanup(bbs.close)
        self.assertTrue(bbs.wait("^The BBS needs a PORT, or an SPORT and a host key$", START), bbs.console)

    def test_key_fails(self) -> None:
        """A key that cannot be read later: telnet goes on, and so does SSH once
        the key is back. The log tells each once."""
        bbs = self.start_ssh(self.WATCH)
        self.listens(bbs, "5/1", "5/0", "5/1", "0/0")
        self.public = public_key(self.card, self.tmp)
        subprocess.run(["mren", "-i", self.card, KEY, "::NICE/SSH/AWAY"], check=True)
        s = self.ssh(bbs)
        self.assertIn("(Y/N)? ", s.until("(Y/N)? "))
        s.close_now()                   # so that a channel listens anew
        self.assertTrue(bbs.wait("^the SSH host key cannot be read: No SSH host key$"), bbs.console)
        a = self.login(bbs)
        c = self.ssh_login(bbs, "carl") # on the last channel that has the key
        time.sleep(11)                  # for more tries than one
        subprocess.run(["mren", "-i", self.card, "::NICE/SSH/AWAY", KEY], check=True)
        self.assertTrue(bbs.wait("^the SSH host key is read again$"), bbs.console)
        self.leave(c)
        self.ssh_login(bbs, "bo")
        self.assertIn("BO ", self.ask(a, "w"))
        self.assertEqual(bbs.console.count("cannot be read"), 1, bbs.console)
        self.assertNotRegex(bbs.console, r" in \d+$")

    def test_ends(self) -> None:
        """The last words of the BBS arrive, also for one who has not logged in,
        who is reset after them, and a caller who is killed has hung up."""
        bbs = self.start_ssh("@SET LOGIN = 2: IDLE = 0.05\r")
        s = self.ssh(bbs)
        self.assertIn("\r\nYou did not log in in time. Goodbye.\r\n", s.until("Goodbye.\r\n"))
        self.assertEqual(s.status(), 255)
        s = self.ssh_login(bbs)
        self.assertIn("\r\nYou were idle for too long. Goodbye.\r\n", s.until("closed."))
        self.assertEqual(s.status(), 0)
        s = self.ssh_login(bbs)
        s.close_now()
        self.assertTrue(bbs.wait("  (hung up|lost, .*)$"), bbs.console)
        self.assertNotIn("gone, reset", bbs.console)
        self.assertNotRegex(bbs.console, r" in \d+$")

    def test_no_ssh(self) -> None:
        """A caller of SSH's port who does not speak it ends in the log, and is no
        error of the BBS."""
        bbs = self.start_ssh()
        with socket.create_connection((bbs.host, bbs.ssh_port), timeout=10) as s:
            s.sendall(b"GET / HTTP/1.0\r\n\r\n")
            self.assertTrue(bbs.wait(rf"  \d  {re.escape(bbs.caller)} +no call, SSH protocol error$"), bbs.console)
        self.ssh_login(bbs)
        self.assertNotRegex(bbs.console, r" in \d+$")


class TestPorts(Calls):
    """Telnet and SSH on the board's four channels."""

    TWO = LOAD + "@SET SPORT = 2222: ASES = 4\r"  # so that the fourth from one address is no refusal

    def dial(self, bbs: Bbs, ssh: bool, name: str) -> Union[Ssh, socket.socket]:
        """A caller of either port, who logs in as name."""
        if ssh:
            return self.ssh_login(bbs, name)
        return self.login(bbs, name)

    def full(self, bbs: Bbs, callers: str) -> None:
        """Another one with SSH is told that the board is full."""
        s = self.ssh(bbs, "dora")
        self.assertIn(FULL.decode() % callers, s.until("again later.\r\n"))
        self.assertEqual(s.status(), 255)

    def no_answer(self, bbs: Bbs, busy: bool) -> None:
        """Nothing listens on PORT. NiceMon passes over a caller while others of
        the port are on, busy, and the caller's TCP tries again. With no others it
        resets the caller."""
        with socket.create_connection((bbs.host, bbs.port), timeout=1) as s:
            with self.assertRaises(TimeoutError if busy else ConnectionResetError):
                s.recv(1)
            # A reset, so that the bridge does not go on trying
            s.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))

    def test_ports(self) -> None:
        """Every order of three callers of the two ports. The fourth is told on
        SPORT that the board is full, and on PORT nobody answers. When one has left,
        both ports have room again."""
        for order in part(tuple(range(8))):
            with self.subTest(order=order):
                bbs = self.start(self.TWO + "RUN\r", "^Port 2323, SSH 2222, Q stops")
                callers = [self.dial(bbs, bool(order >> k & 1), name) for k, name in enumerate(("anna", "bo", "carl"))]
                for _ in range(2):
                    self.full(bbs, "3 callers")
                    time.sleep(0.2)     # until the channel listens again
                self.no_answer(bbs, order < 7)
                self.assertIn("turned away, the board is full", bbs.console)
                self.leave(callers[1])
                self.assertTrue(bbs.wait("  quit$"), bbs.console)
                for ssh in (False, True):
                    self.leave(self.dial(bbs, ssh, "bo"))
                for s in (callers[0], callers[2]):
                    answer = s.ask("r 1") if isinstance(s, Ssh) else self.ask(s, "r 1")
                    self.assertTrue(answer.endswith("There is no message 1.\r\n"), answer)
                self.assertNotRegex(bbs.console, r" in \d+$")
                bbs.close()

    def test_who_listens(self) -> None:
        """The ports of the free channels, as callers come and go."""
        bbs = self.start(self.TWO + self.WATCH + "RUN\r", "^Port ")
        self.listens(bbs, "5/1", "5/0", "5/1", "0/0")
        a = self.login(bbs)       # on channel 2, so channel 4 has its port
        self.listens(bbs, "5/1", "2/0", "5/1", "5/0")
        b = self.login(bbs, "bo")       # on 4, and channel 3 changes ports
        self.listens(bbs, "5/1", "2/0", "5/0", "2/0")
        c = self.ssh_login(bbs, "carl")      # on 1, and the last one is SPORT's
        self.listens(bbs, "2/1", "2/0", "5/1", "2/0")
        b.close()                       # 4 gets PORT, which has no other
        self.listens(bbs, "2/1", "2/0", "5/1", "5/0")
        a.close()                       # 2 gets SPORT, as each port has one
        self.listens(bbs, "2/1", "5/1", "5/1", "5/0")
        self.leave(c)                   # 1 gets PORT, and 4 is not needed
        self.listens(bbs, "5/0", "5/1", "5/1", "0/0")

    def test_ssh_alone(self) -> None:
        bbs = self.start(LOAD + "@SET PORT = 0: SPORT = 2222\rRUN\r", "^Port SSH 2222, ")
        self.ssh_login(bbs)
        self.no_answer(bbs, False)

    def test_one_caller(self) -> None:
        """With NCH = 1 there are two channels, one for each port."""
        bbs = self.start(self.TWO + ONE + "RUN\r", "^Port ")
        for ssh in (False, True, False):
            s = self.dial(bbs, ssh, "anna")
            self.full(bbs, "1 caller")
            self.no_answer(bbs, not ssh)
            self.leave(s)
            time.sleep(0.3)


class Frozen(sshpeer.Ssh):
    """A caller who takes no more once the server ends the channel, and does not
    close."""

    def take(self, c: Conn, payload: bytes) -> None:
        if payload[0] not in (sshpeer.CH_REQUEST, sshpeer.EOF, sshpeer.CLOSE):
            super().take(c, payload)

    def on_fin(self, c: Conn) -> None:
        self.got_fin = True


class Narrow(sshpeer.Ssh):
    """A caller whose window takes 50 bytes and no more."""

    def __init__(self, *args: Any) -> None:
        super().__init__(*args)
        self.my_win = 50


class TestSshLimits(Calls):
    """The limits of an address, and callers who break SSH or stop."""

    SSH = LOAD + "@SET SPORT = 2222\r"
    # A round of the loop that took longer than all before it, in ms
    HELD = ("@SET Z8 = 100000: Z9 = 0\r@ROUND IF Z9 > 0 AND TI - Z9 > Z8 THEN Z8 = TI - Z9: PRINT \"held\"; Z8 DIV 1000\r"
            "@ROUND Z9 = TI\r")
    REGISTER = f"y\r{PASSWORD}\r{PASSWORD}\r".encode()

    def peer(self, bbs: Bbs, kind: type = sshpeer.Ssh, mode: str = "", data: bytes = b"", ip: str = "10.0.0.3") -> Conn:
        """A caller of raw packets from ip, whose mode says what it breaks."""
        path = os.path.join(self.tmp, "host.pub")
        self.public = self.public or public_key(self.card, self.tmp)
        with open(path, "w") as f:
            f.write(self.public)
        return bbs.connect(kind(sshpeer.public_raw(path), mode, data, b"zoe"), ip, 2222)

    def refused(self, s: Ssh) -> None:
        """ssh is reset before the handshake, and gets no text."""
        s.until("reset by")
        self.assertEqual(s.status(), 255)
        self.assertNotIn(b"NICE BBS", s.out)

    def test_faults(self) -> None:
        """Each is a line of the log at most, on its own channel, and no error of
        the BBS, which more than EMAX of them would start again. A NiceMon
        after V4.1 has an error of its own, 88, for no strict key exchange."""
        bbs = self.start(self.SSH + "@EMAX EMAX = 3: ETIME = 900000000: EC = 0: ET = 0\rRUN\r", "^Port ")
        self.ssh_login(bbs)
        protocol = "SSH protocol error"
        for mode, why in (("badver", protocol), ("noalg", "No SSH algorithm in common"),
                          ("nostrict", "(No SSH algorithm in common|No strict SSH key exchange)"),
                          ("nohostkey", "No SSH algorithm in common"),
                          ("flip", "Bad SSH packet"), ("zero", protocol), ("long", protocol), ("nochan", protocol),
                          ("overwin", protocol), ("badchan", protocol), ("drop", "")):
            with self.subTest(mode=mode):
                before = len(bbs.console)
                c = self.peer(bbs, mode=mode)
                end = time.monotonic() + 10
                while not (c.got_fin or c.reset) or why and not re.search(why, bbs.console[before:]):
                    self.assertLess(time.monotonic(), end, (c.got_fin, bbs.console[before:]))
                    time.sleep(0.02)
                with bbs.peer.lock:
                    c.close()
                time.sleep(0.2)
                lines = bbs.console[before:].splitlines()
                if why:
                    self.assertRegex(lines[-1], rf"  \d  10\.0\.0\.3         (no call|lost), {why}$")
                self.assertLessEqual(len(lines), 2, lines)
        self.ssh_login(bbs, "bo")
        self.assertNotRegex(bbs.console, r" in \d+$|Too many errors")

    def test_stops(self) -> None:
        """A handshake that stops holds its channel for NiceMon's 30 s, and others
        are served."""
        bbs = self.start(self.SSH + self.HELD + "RUN\r", "^Port ")
        start = time.monotonic()
        self.peer(bbs, mode="slow")
        a = self.login(bbs)
        b = self.ssh_login(bbs, "bo")
        self.assertIn("BO ", self.ask(a, "w"))
        self.assertIn("ANNA ", b.ask("w"))
        self.assertTrue(bbs.wait("  10\\.0\\.0\\.3 +no call, ", 40), bbs.console)
        self.assertGreater(time.monotonic() - start, 25)
        self.ssh_login(bbs, "carl")
        self.assertNotRegex(bbs.console, r" in \d+$")

    def test_sessions_of_an_address(self) -> None:
        """ASES counts the callers of both ports, and those in the handshake. The
        log has one line in a minute."""
        bbs = self.start(self.SSH + "@SET ASES = 2: ACON = 1000\rRUN\r", "^Port ")
        a = self.login(bbs)
        b = self.ssh_login(bbs, "bo")
        for _ in range(2):
            self.refused(self.ssh(bbs, "carl"))
            time.sleep(0.2)
        self.assertEqual(len(re.findall("refused, 2 callers from this address$", bbs.console, re.M)), 1, bbs.console)
        self.assertNotIn("no call", bbs.console)
        self.ask(a, "l")
        self.leave(b)
        self.ssh_login(bbs, "carl")

    def test_handshakes_of_an_address(self) -> None:
        bbs = self.start(self.SSH + self.WATCH + "@SET ASES = 2: ACON = 1000\rRUN\r", "^Port ")
        self.listens(bbs, "5/1", "5/0", "5/1", "0/0")
        for _ in range(2):
            self.peer(bbs, mode="slow", ip=bbs.caller)
        self.listens(bbs, "6/1", "5/0", "6/1", "5/1")
        self.refused(self.ssh(bbs))
        s = self.connect(bbs)
        self.assertIn("There are 2 callers from your address already.", self.rest(s))

    def test_connections_of_an_address(self) -> None:
        """ACON counts the calls of both ports, each once, and another address is
        served."""
        bbs = self.start(self.SSH + "@SET ASES = 3: ACON = 4\rRUN\r", "^Port ")
        for name in ("anna", "bo"):
            self.leave(self.login(bbs, name))
            self.leave(self.ssh_login(bbs, name + "x"))
        self.refused(self.ssh(bbs))
        self.assertTrue(bbs.wait("refused, more than 4 connections in a minute from this address$"), bbs.console)
        time.sleep(0.2)
        self.refused(self.ssh(bbs))
        self.assertEqual(bbs.console.count("refused, "), 1, bbs.console)
        self.peer(bbs, data=self.REGISTER)
        self.assertTrue(bbs.wait("  10\\.0\\.0\\.3 +logged in as ZOE$"), bbs.console)

    def held(self, bbs: Bbs) -> int:
        """The longest round of the loop yet, in ms."""
        return max([0] + [int(ms) for ms in re.findall(r"^held ?(\d+)$", bbs.console, re.M)])

    def test_not_closing(self) -> None:
        """One who has not logged in and does not close does not hold the board.
        Neither does a user after Q, nor anybody whose packet is bad, which held it
        for 3 s before NiceMon V4.1 (NiceMonMEGA65 #271)."""
        bbs = self.start(self.SSH + self.HELD + "@SET LOGIN = 3\rRUN\r", "^Port ")
        self.peer(bbs, Frozen, data=b"n\r")
        self.assertTrue(bbs.wait("10\\.0\\.0\\.3 +no login in 3 seconds, logged off$"), bbs.console)
        time.sleep(3)
        self.assertLess(self.held(bbs), 1000, bbs.console)
        times = []
        for mode, data, why in (("", self.REGISTER + b"q\r", "quit"), ("flip", b"", "no call, Bad SSH packet")):
            self.peer(bbs, Frozen, mode, data)
            self.assertTrue(bbs.wait(rf"10\.0\.0\.3 +{why}$"), bbs.console)
            time.sleep(4)
            times.append(self.held(bbs))
            self.assertLess(times[-1], 1000, bbs.console)
        print("held by a user's Q, and after it by a bad packet at most", times, "ms")
        self.ssh_login(bbs, "bo")

    def test_closes_in_a_page(self) -> None:
        """One who closes with bytes on the way to it leaves the channel
        after TCLOSE."""
        bbs = self.start(self.SSH + "RUN\r", "^Port ")
        for k in range(1, 4):
            c = self.peer(bbs, Narrow, data=b"n\r")
            self.assertTrue(bbs.wait("  10\\.0\\.0\\.3 +connected with SSH$", count=k), bbs.console)
            time.sleep(0.5)
            with bbs.peer.lock:
                c.close()
        self.assertTrue(bbs.wait("  10\\.0\\.0\\.3 +lost, closed by the caller$", 15, 3), bbs.console)
        self.ssh_login(bbs)
        self.assertNotRegex(bbs.console, r" in \d+$")

    def test_new_keys(self) -> None:
        """ssh exchanges the keys again in the middle of a page."""
        bbs = self.start(self.SSH + "RUN\r", "^Port ")
        s = self.ssh(bbs, "anna", "RekeyLimit=1K", "LogLevel=DEBUG1")
        s.until("(Y/N)? ")
        s.ask("y", "\r\nPassword: ")
        s.ask(PASSWORD, "\r\nAgain: ")
        s.ask(PASSWORD)
        s.ask("p", "Subject: ")
        s.ask("long", " 1: ")
        lines = [f"{k} ".ljust(78, "x") for k in range(1, 20)]
        for k, line in enumerate(lines):
            s.ask(line, f"{k + 2:2}: ")
        s.ask(".")
        for _ in range(3):
            text = re.sub(r"debug1: .*\r*\n", "", s.ask("r 1"))
            for line in lines:
                self.assertIn(line + "\r\n", text)
        self.assertGreater(s.out.count(b"SSH2_MSG_NEWKEYS received"), 3)
        self.assertNotRegex(bbs.console, r" in \d+$")


class Bot(sshpeer.Ssh):
    """A caller who logs in with a password, if the mode is "password", asks to run
    a command in place of a shell, and stays."""

    def terminal(self, c: Conn) -> None:
        self.request(c, b"exec", True, sshpeer.string(b"uname -a"))


class TestBots(Calls):
    """What programs that look for a computer to break into do once they are in."""

    peer, free, junk = TestSshLimits.peer, test_bbs.TestHostile.free, test_bbs.TestHostile.junk
    SSH = LOAD + "@SET SPORT = 2222: ASES = 4: ACON = 1000\r" + test_bbs.TestHostile.MEMORY + "RUN\r"

    def bot(self, bbs: Bbs, *args: str, options: Sequence[str] = (), user: str = "root",
            data: bytes = b"") -> "subprocess.CompletedProcess[bytes]":
        """ssh with no terminal, which sends data, and its end: the output, and the status."""
        self.public = self.public or self.host_key(bbs)
        known = os.path.join(self.tmp, "known")
        with open(known, "w") as f:
            f.write(f"[{bbs.host}]:{bbs.ssh_port} {self.public}\n")
        return subprocess.run(
            ["ssh", "-F", "/dev/null", "-p", str(bbs.ssh_port), "-o", "StrictHostKeyChecking=yes",
             "-o", f"UserKnownHostsFile={known}", "-o", "BatchMode=yes", "-T", *options, f"{user}@{bbs.host}", *args],
            input=data, capture_output=True, timeout=60)

    def served(self, bbs: Bbs, user: str = "anna") -> None:
        """A user gets in and out after the bots, and none of them was an error."""
        self.leave(self.ssh_login(bbs, user))
        self.assertNotRegex(bbs.console, r" in \d+$|Too many errors")

    def test_requests(self) -> None:
        """A command, a transfer of files, and tunnels are refused at once, with no
        session of the BBS, more of them than it has channels. Each has a line in the log."""
        bbs = self.start(self.SSH, "^Port ")
        lines = 0
        for name, args, options, why in (
                ("command", ["uname -a"], [], "exec request failed"),
                ("files", ["sftp"], ["-s"], "subsystem request failed"),
                ("tunnel", [], ["-W", "1.1.1.1:80"], "stdio forwarding failed"),
                ("tunnel back", ["true"], ["-R", "8080:localhost:80"], "remote port forwarding failed"),
                ("long command", ["echo " + "x" * 3000], [], "")):
            with self.subTest(name=name):
                start = time.monotonic()
                res = self.bot(bbs, *args, options=options)
                self.assertEqual((res.returncode, res.stdout), (255, b""), res.stderr)
                self.assertIn(why, res.stderr.decode())
                self.assertLess(time.monotonic() - start, 10)
                lines += 1
                self.assertTrue(bbs.wait(rf"  \d  {re.escape(bbs.caller)} +no call, hung up$", count=lines), bbs.console)
        self.assertEqual(bbs.console.count("no call, "), lines, bbs.console)
        self.assertNotIn("connected with SSH", bbs.console)
        self.served(bbs)

    def test_commands(self) -> None:
        """Commands that are typed at a shell are answers to the BBS's questions."""
        bbs = self.start(self.SSH, "^Port ")
        res = self.bot(bbs, data=b"uname -a\ncat /proc/cpuinfo | grep name\nexit\n")
        text = res.stdout.decode()
        self.assertIn("There is no user ROOT, and that name cannot be registered.", text)
        self.assertIn("There is no user UNAME -A. Register this name (Y/N)? ", text)
        self.assertTrue(bbs.wait("  hung up$"), bbs.console)
        self.assertNotRegex(bbs.console, "registered |logged in")
        self.served(bbs)

    def test_stays(self) -> None:
        """One who asks for a command, and waits, with a password or with none, has
        its channel for the 30 s of a handshake, while others are served."""
        bbs = self.start(self.SSH, "^Port ")
        for mode in ("", "password"):
            self.peer(bbs, Bot, mode)
        self.served(bbs)
        self.assertTrue(bbs.wait("  10\\.0\\.0\\.3 +no call, SSH handshake too slow$", 40, 2), bbs.console)
        self.served(bbs)

    def test_junk(self) -> None:
        """Junk in each state of a session, again and again: no error, and as many words
        are free after one time as after the one before, with the heap's holes. The
        first time may leave some strings shorter, but a leak takes words each time."""
        self.kind = LinkedBbs
        bbs = self.start(self.SSH, "^Port ")
        self.free(bbs)                  # the channels listen by then
        self.served(bbs)
        for _ in range(55):             # the log's latest lines are as many as they get
            self.connect(bbs).close()
            time.sleep(0.05)
        login = f"{PASSWORD}\r".encode()
        frees: List[int] = []
        while len(frees) < 2 or frees[-1] != frees[-2]:
            self.assertLess(len(frees), 4, frees)
            rnd = random.Random(3)
            for user, data in (("@", b""), ("nobody", b""), ("nobody", b"y\r"), ("anna", b""), ("anna", login),
                               ("anna", login + b"p\r"), ("anna", login + b"p\rx\r")):
                with self.subTest(user=user, data=data):
                    res = self.bot(bbs, user=user, data=data + self.junk(rnd, 500))
                    self.assertIn(b"NICE BBS", res.stdout)
            frees.append(self.free(bbs))
        self.served(bbs, "bo")


class TestTools(unittest.TestCase):
    """The bridge's port for SSH, the card's host key, and tools/hostkey.py."""

    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = tmp.name
        self.card = shutil.copy(CARD, tmp.name)

    def ssh(self, bbs: Bbs, public: str) -> Ssh:
        ssh = Ssh(bbs.ssh_port, public, self.tmp)
        self.addCleanup(ssh.close)
        return ssh

    def test_both_ports(self) -> None:
        """A caller of each port at once, and the key that ssh expects."""
        public = public_key(self.card, self.tmp)
        self.assertEqual(SSH_PORT, 2222, "that of ECHO")
        bbs = Bbs(self.card, keys='IP "10.0.0.9"\r' + "\r".join(ECHO) + "\rRUN\r")
        self.addCleanup(bbs.close)
        self.assertTrue(bbs.wait("^READY NOW$", START), bbs.console)
        self.assertIn(f"\n{fingerprint(public)}\n", bbs.console)
        ssh = self.ssh(bbs, public)
        self.assertEqual(ssh.until("."), "Hello anna.")
        with socket.create_connection((bbs.host, bbs.port), timeout=10) as s:
            self.assertEqual(s.recv(100), b"Hello .")
            ssh.type("over SSH;")
            self.assertEqual(ssh.until(";"), "over SSH;")
            s.sendall(b"Q")
            self.assertEqual(s.recv(100), b"Q")
            self.assertEqual(s.recv(100), b"")
        ssh.type("Q")
        self.assertEqual(ssh.status(), 0)
        self.assertTrue(bbs.wait("^BOTH DONE$"), bbs.console)

    def test_wrong_key(self) -> None:
        """ssh does not log in to a board that has another key than it knows."""
        other = os.path.join(self.tmp, "other")
        subprocess.run(["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", other], check=True)
        with open(other + ".pub") as f:
            public = " ".join(f.read().split()[:2])
        bbs = Bbs(self.card, keys='IP "10.0.0.9"\r' + "\r".join(ECHO) + "\rRUN\r")
        self.addCleanup(bbs.close)
        self.assertTrue(bbs.wait("^READY NOW$", START), bbs.console)
        ssh = self.ssh(bbs, public)
        self.assertIn("REMOTE HOST IDENTIFICATION HAS CHANGED", ssh.until("verification failed."))
        self.assertEqual(ssh.status(), 255)

    def hostkey(self, port: str) -> "subprocess.CompletedProcess[str]":
        return subprocess.run([sys.executable, os.path.join(REPO, "tools", "hostkey.py"), "--tcp", port],
                              capture_output=True, text=True, env=dict(os.environ, NICEMON=NICEMON), timeout=60)

    def test_hostkey(self) -> None:
        """A new key on a card with no folder for it, which then stays."""
        subprocess.run(["mdeltree", "-i", self.card, "::NICE/SSH"], check=True)
        env = dict(os.environ, SDL_VIDEODRIVER="dummy", SDL_AUDIODRIVER="dummy")
        emu = subprocess.Popen([WINDOWED, "--window", "--link", "0", "--sd0", self.card, ROM], env=env,
                               stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
        self.addCleanup(emu.wait)
        self.addCleanup(emu.terminate)
        assert emu.stderr is not None
        self.addCleanup(emu.stderr.close)
        found = re.search(r"port (\d+)", emu.stderr.readline().decode())
        assert found
        made = self.hostkey(found[1])
        self.assertEqual(made.returncode, 0, made.stderr)
        public = public_key(self.card, self.tmp)
        self.assertEqual(made.stdout, fingerprint(public) + "\n")
        again = self.hostkey(found[1])
        self.assertEqual((again.returncode, again.stdout), (1, ""))
        self.assertIn("already", again.stderr)
        self.assertEqual(public_key(self.card, self.tmp), public)


def main(argv: List[str]) -> None:
    global CARD
    if len(argv) < 2:
        sys.exit(__doc__)
    CARD = test_bbs.CARD = argv.pop(1)
    unittest.main(argv=argv)


if __name__ == "__main__":
    main(sys.argv)
