#!/usr/bin/env python3
"""Call the board with OpenSSH's ssh, through tools/bridge.py.

Usage: tests/test_ssh.py CARD

CARD has a host key, as "make card" makes it.
"""

import os
import pty
import re
import select
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import unittest
from typing import List

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))
from bridge import NICEMON, REPO, ROM, SSH_PORT, WINDOWED, Bbs  # noqa: E402

CARD = ""
START = 90                              # the seconds for a start, which takes 2 on a quiet PC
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

    def type(self, text: str) -> None:
        os.write(self.master, text.encode())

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

    def close(self) -> None:
        if self.process.poll() is None:
            self.process.kill()
        self.process.wait()
        os.close(self.master)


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
    CARD = argv.pop(1)
    unittest.main(argv=argv)


if __name__ == "__main__":
    main(sys.argv)
