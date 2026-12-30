#!/usr/bin/env python3
"""Call the BBS with OpenSSH's ssh, through tools/bridge.py.

Usage: tests/test_ssh.py CARD

CARD has a host key, as "make card" makes it.
"""

import os
import pty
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
from typing import List, Union

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))
from bridge import NICEMON, REPO, ROM, SSH_PORT, WINDOWED, Bbs  # noqa: E402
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

    def __init__(self, port: int, public: str, tmp: str, user: str = "anna", *options: str) -> None:
        known = os.path.join(tmp, f"known{time.monotonic_ns()}")
        with open(known, "w") as f:
            f.write(f"[127.0.0.1]:{port} {public}\n")
        self.master, slave = pty.openpty()
        settings = ["StrictHostKeyChecking=yes", f"UserKnownHostsFile={known}", "GlobalKnownHostsFile=/dev/null",
                    "IdentitiesOnly=yes", "IdentityFile=/dev/null", *options]
        self.process = subprocess.Popen(
            ["ssh", "-F", "/dev/null", "-p", str(port), *(x for s in settings for x in ("-o", s)), f"{user}@127.0.0.1"],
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

    # The state and the port of each channel, 1 for SPORT, in a line when one changes
    WATCH = ('@SET WA$ = ""\r@ROUND A$ = "": FOR N = 1 TO NF: A$ += " " + STR$(TCPSTATE(N)) + "/" + STR$(LI(N)): NEXT N\r'
             '@ROUND IF A$ <> WA$ THEN WA$ = A$: PRINT "now"; A$\r')

    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = tmp.name
        self.public = ""

    def ssh(self, bbs: Bbs, user: str = "anna", *options: str) -> Ssh:
        self.public = self.public or public_key(self.card, self.tmp)
        ssh = Ssh(bbs.ssh_port, self.public, self.tmp, user, *options)
        self.addCleanup(ssh.close)
        return ssh

    def ssh_login(self, bbs: Bbs, user: str = "anna") -> Ssh:
        """Logs in, or registers first."""
        s = self.ssh(bbs, user)
        if f"  registered {user.upper()}\n" in bbs.console:
            s.until("\r\nPassword: ")
        else:
            s.until("(Y/N)? ")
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
            time.sleep(0.02)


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
        key = fingerprint(public_key(self.card, self.tmp))
        self.assertIn(f"\nthe SSH host key is SHA256:\n{key[7:]}\n", bbs.console)
        s = self.ssh(bbs)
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

    TWO = LOAD + "@SET SPORT = 2222\r"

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
