#!/usr/bin/env python3
"""Run the BBS in niceemu, with a TCP port of the PC passed on to it.

Usage: tools/bridge.py [--port 2323] CARD

CARD is the image of a card with NICE/BBS/BBS.BAS, which the BBS writes
to. Then "telnet localhost 2323" is a caller. Ctrl-C ends it. niceemu
takes no keys while it runs, as a read of its console would stop it
until one came, so Q does not reach the BBS here.

niceemu's Ethernet goes to the peer of NiceMonMEGA65's tcppeer.py, and
each connection to the PC's port becomes one from that peer to the BBS,
whose bytes, FIN, and RST are passed on both ways. NICEMON is the
checkout of NiceMonMEGA65, ../NiceMonMEGA65 by default. Every caller has
the peer's address, 10.0.0.2, on the board. The tests import Bbs.
"""

import argparse
import os
import re
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
from typing import IO, List, Optional

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
NICEMON = os.path.abspath(os.environ.get("NICEMON", os.path.join(REPO, "..", "NiceMonMEGA65")))
NICEEMU = os.path.join(NICEMON, "nice_cpu", "emulator", "zig-out", "bin", "niceemu")
ROM = os.path.join(NICEMON, "build", "rom_test.bin")
for _path, _how in ((NICEEMU, f"make -C {NICEMON}/nice_cpu/emulator build"),
                    (ROM, f"make -C {NICEMON} build/rom_test.bin")):
    if not os.path.exists(_path):
        sys.exit(f"no {_path}: '{_how}' builds it, and NICEMON=DIR names another checkout")
sys.path.insert(0, os.path.join(NICEMON, "tools"))
from lib.tcppeer import Conn, Peer, Script  # noqa: E402

BBS_PORT = 2323                         # PORT in src/bbs.bas
WINDOW = 8192                           # the bytes held for a side that reads slowly
KEYS = 'IP "10.0.0.9"\rRUN "BBS/BBS"\r'


class Passage(Script):
    """One connection: what the PC's socket gives goes to the board, and
    back. All of it runs in the peer's thread, and never waits."""

    window = WINDOW

    def __init__(self, sock: socket.socket) -> None:
        self.sock = sock
        self.sock.setblocking(False)
        self.held = b""                 # from the board, not yet taken by the socket
        self.eof = False                # the PC's side sent its FIN
        self.shut = False               # and the board's FIN was passed on
        self.over = False

    def on_data(self, c: Conn, data: bytes) -> None:
        self.held += data
        self.flush(c)

    def on_fin(self, c: Conn) -> None:
        """The PC's side answers it with a FIN of its own, when it wants."""

    def on_tick(self, c: Conn, now: float) -> None:
        if self.over:
            return
        if c.reset or c.rsts:           # a reset, or no one listens on the port
            self.end(c, reset=True)
            return
        self.flush(c)
        self.fill(c)
        if self.over:
            return
        if c.got_fin and not self.held and not self.shut:
            self.shut = True
            try:
                self.sock.shutdown(socket.SHUT_WR)
            except OSError:
                pass
        if self.shut and c.fin_sent and c.snd_una == c.snd_nxt:
            self.end(c)

    def flush(self, c: Conn) -> None:
        """To the PC, and the window of the rest to the board."""
        if self.held and not self.over:
            try:
                self.held = self.held[self.sock.send(self.held):]
            except BlockingIOError:
                pass
            except OSError:             # the PC's side is gone
                c.rst()
                self.end(c)
                return
        was, c.window = c.window, max(0, WINDOW - len(self.held))
        if was == 0 and c.window:
            c.ack_now()

    def fill(self, c: Conn) -> None:
        """From the PC, also before the board has answered."""
        while not self.eof and not self.over and len(c.out) < WINDOW:
            try:
                data = self.sock.recv(4096)
            except BlockingIOError:
                return
            except OSError:
                c.rst()
                self.end(c)
                return
            if data:
                c.send(data)
            else:
                self.eof = True
                c.close()

    def end(self, c: Conn, reset: bool = False) -> None:
        """Closes the socket, with a RST for a reset."""
        self.over = True
        c.state = "CLOSED"
        if reset:
            self.sock.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
        self.sock.close()


class Bbs:
    """niceemu with the card's image card, or none for "", and its console's input keys,
    and the port of the PC for its callers: a free one when port is 0."""

    host = "127.0.0.1"                  # where a caller connects
    caller = "10.0.0.2"                 # and what the board sees

    def __init__(self, card: str, port: int = 0, keys: str = KEYS) -> None:
        self.server = socket.create_server(("127.0.0.1", port))
        self.port: int = self.server.getsockname()[1]
        self.peer = Peer()
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
            s.bind(("127.0.0.1", 0))
            self.peer.emu_port = s.getsockname()[1]
        self.console = ""               # what the board printed
        self.input = tempfile.NamedTemporaryFile("w", suffix=".keys")
        self.input.write(keys)
        self.input.flush()
        self.emu = subprocess.Popen(
            [NICEEMU, "-i", self.input.name, *(["--sd0", card] if card else []),
             "--eth-udp", f"127.0.0.1:{self.peer.emu_port}",
             "--eth-peer", f"127.0.0.1:{self.peer.port}", ROM],
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        assert self.emu.stdout is not None
        self.threads = [threading.Thread(target=self.peer.run, daemon=True),
                        threading.Thread(target=self.accept, daemon=True),
                        threading.Thread(target=self.read, args=(self.emu.stdout,), daemon=True)]
        self.echo = False               # whether the console goes to stdout too
        for t in self.threads:
            t.start()

    def accept(self) -> None:
        while True:
            try:
                sock, _ = self.server.accept()
            except OSError:             # the server's socket is closed
                return
            self.connect(Passage(sock))

    def connect(self, script: Script) -> Conn:
        """A caller with a Script of its own, for what no real stack does."""
        with self.peer.lock:
            return self.peer.connect(BBS_PORT, script)

    def read(self, out: IO[bytes]) -> None:
        while True:
            data = os.read(out.fileno(), 4096)
            if not data:
                return
            text = data.decode("latin-1").replace("\r", "")
            self.console += text
            if self.echo:
                print(text, end="", flush=True)

    def wait(self, pattern: str, seconds: float = 20, count: int = 1) -> bool:
        """Whether the console shows the pattern count times in time."""
        end = time.monotonic() + seconds
        while len(re.findall(pattern, self.console, re.M)) < count:
            if time.monotonic() > end:
                return False
            time.sleep(0.02)
        return True

    def close(self) -> None:
        self.server.close()
        self.emu.terminate()
        self.emu.wait()
        self.peer.stop = True
        self.input.close()

    def __enter__(self) -> "Bbs":
        return self

    def __exit__(self, *_: object) -> None:
        self.close()


def main(argv: Optional[List[str]] = None) -> None:
    p = argparse.ArgumentParser(description="Run the BBS in niceemu, on a TCP port of the PC.")
    p.add_argument("--port", type=int, default=BBS_PORT, help="the PC's port (default 2323)")
    p.add_argument("card", help="the card's image, with NICE/BBS/BBS.BAS")
    args = p.parse_args(argv)
    try:
        bbs = Bbs(args.card, args.port)
    except OSError as e:
        sys.exit(f"bridge.py: {e.strerror}")
    with bbs:
        bbs.echo = True
        print(f"telnet localhost {bbs.port} calls the BBS, and Ctrl-C ends it", flush=True)
        try:
            bbs.emu.wait()
        except KeyboardInterrupt:
            print()


if __name__ == "__main__":
    main()
