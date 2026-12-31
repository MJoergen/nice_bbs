#!/usr/bin/env python3
"""A caller of the BBS with OpenSSH's ssh, which a tool uses as a socket.

SshSocket is one end of a pair of sockets, whose other end is the input and
the output of ssh, with no terminal. The login name is @, which is no name
for the BBS, so it asks for one as over telnet. The TCP connection is made
here, and ssh gets it from HAND_OVER, so that reset can end it with a RST.
The first call keeps the board's host key, and a later one with another key
fails.
"""

import atexit
import os
import shutil
import signal
import socket
import struct
import subprocess
import sys
import tempfile

# ssh runs it as its ProxyCommand: it takes the connection from the path, and
# gives it to ssh on its output, for ProxyUseFdpass
HAND_OVER = ("import socket, sys; s = socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); "
             "f = socket.recv_fds(s, 1, 1)[1]; "
             "socket.send_fds(socket.socket(fileno=1), [b'x'], f)")
FOLDER = tempfile.mkdtemp()             # the known host, and the paths of HAND_OVER
atexit.register(shutil.rmtree, FOLDER, True)


def host_key(host: str, port: int) -> str:
    """The type and the key that the board shows a caller, who then goes."""
    with SshSocket(host, port) as s:
        s.recv(1)                       # the shell is open, so ssh has kept the key
    with open(os.path.join(FOLDER, "known")) as f:
        for line in f:
            name, kind, key = line.split()[:3]
            if name == f"[{host}]:{port}":
                return f"{kind} {key}"
    raise RuntimeError(f"{host} showed no host key")


class SshSocket(socket.socket):
    """What the BBS sends is recv's, and sendall is what the caller types.
    close is a caller whose ssh is killed, unless it has ended. known is a file
    that keeps the host key longer than this program runs."""

    def __init__(self, host: str, port: int, rcvbuf: int = 0, timeout: float = 30,
                 known: str = "") -> None:
        self.tcp = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        if rcvbuf:
            self.tcp.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, rcvbuf)
        self.tcp.settimeout(timeout)
        try:
            self.tcp.connect((host, port))
        except OSError:
            self.tcp.close()
            raise
        self.tcp.setblocking(True)
        path = os.path.join(FOLDER, f"s{self.tcp.fileno()}-{id(self)}")
        known = known or os.path.join(FOLDER, "known")
        mine, other = socket.socketpair()
        super().__init__(fileno=mine.detach())
        with socket.socket(socket.AF_UNIX) as server:
            server.bind(path)
            server.listen()
            server.settimeout(timeout)
            settings = [f"ProxyCommand={sys.executable} -c \"{HAND_OVER}\" {path}", "ProxyUseFdpass=yes",
                        "StrictHostKeyChecking=accept-new", f"UserKnownHostsFile={known}",
                        "GlobalKnownHostsFile=/dev/null", "IdentitiesOnly=yes", "IdentityFile=/dev/null",
                        "HashKnownHosts=no", "LogLevel=ERROR"]
            self.ssh = subprocess.Popen(
                ["ssh", "-F", "/dev/null", "-T", "-p", str(port), *(x for s in settings for x in ("-o", s)),
                 "-l", "@", host], stdin=other.fileno(), stdout=other.fileno(), stderr=subprocess.DEVNULL,
                start_new_session=True)
            other.close()
            with server.accept()[0] as helper:
                socket.send_fds(helper, [b"x"], [self.tcp.fileno()])
        os.unlink(path)
        self.settimeout(timeout)

    def pause(self) -> None:
        """ssh takes no more from the board, until resume."""
        self.ssh.send_signal(signal.SIGSTOP)

    def resume(self) -> None:
        self.ssh.send_signal(signal.SIGCONT)

    def reset(self) -> None:
        """A RST, as from a caller whose machine went away."""
        self.tcp.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
        self.close()

    def close(self) -> None:
        if self.fileno() < 0:
            return
        if self.ssh.poll() is None:
            self.ssh.kill()
        self.ssh.wait()
        self.tcp.close()
        super().close()
