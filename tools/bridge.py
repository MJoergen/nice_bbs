#!/usr/bin/env python3
"""Run the BBS in niceemu, with a TCP port of the PC passed on to it.

Usage: tools/bridge.py [--port 2323] [--ssh-port 2222] [--window] CARD
       tools/bridge.py --call [HOST:]PORT CARD

CARD is the image of a card with NICE/BBS/SERVER.BAS, which the BBS writes
to. Then "telnet localhost 2323" is a caller. A second port of the PC goes
to the board's port for SSH, 2222. Ctrl-C ends it. Without
--window the sysop's screen is off, and the log is printed. niceemu takes
no keys then, as a read of its console would stop it until one came, so Q
does not reach the BBS. With --window, niceemu's window has the sysop's
screen, and the keys typed into it. That needs a niceemu built with its
window, build/emu/bin/niceemu, which "make emu" builds.

With --call, niceemu's window has the client, NICE/BBS/CLIENT.BAS of the
card, whose calls to 10.0.0.2, port 2323, go to PORT of HOST, or of the PC.

niceemu's Ethernet goes to the peer of NiceMonMEGA65's tcppeer.py, and
each connection to one of the PC's ports becomes one from that peer to the BBS,
whose bytes, FIN, and RST are passed on both ways. NICEMON is the
checkout of NiceMonMEGA65, ../NiceMonMEGA65 by default. Every caller has
the peer's address, 10.0.0.2, on the board, but a Script of a test that
names another one. The tests import Bbs, and
LinkedBbs, whose console is on niceemu's debug link, so that a test can
press a key during a run and read the screen. LinkedClient is the same with
the client.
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
from typing import IO, List, Optional, Set, Tuple

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
NICEMON = os.path.abspath(os.environ.get("NICEMON", os.path.join(REPO, "..", "NiceMonMEGA65")))
NICEEMU = os.path.join(NICEMON, "nice_cpu", "emulator", "zig-out", "bin", "niceemu")
# ROM=FILE has the tests run on another ROM than the checkout's, such as a release's
ROM = os.environ.get("ROM") or os.path.join(NICEMON, "build", "rom_test.bin")
# The Nexys4DDR's ROM, for its client with SSH, and the SSH.BIN of the same version
ROM32 = os.environ.get("ROM32") or os.path.join(NICEMON, "build", "rom_test_32k.bin")
SSHBIN = os.environ.get("SSHBIN") or os.path.join(NICEMON, "tls", "build", "ssh.bin")
WINDOWED = os.path.join(REPO, "build", "emu", "bin", "niceemu")
for _path, _how in ((NICEEMU, f"make -C {NICEMON}/nice_cpu/emulator build"),
                    (ROM, f"make -C {NICEMON} build/rom_test.bin")):
    if not os.path.exists(_path):
        sys.exit(f"no {_path}: '{_how}' builds it, and NICEMON=DIR names another checkout")
sys.path.insert(0, os.path.join(NICEMON, "tools"))
from lib.boardlink import CONTROL, PAUSE, RAM, Link, Tcp  # noqa: E402
from lib.tcppeer import (PEER_IP, PEER_MAC, SYN, Conn, Peer, Script, Segment, csum,  # noqa: E402
                         ip_frame, tcp_payload)
from places import CLIENT, SOURCE, numbered  # noqa: E402

# PORT in src/server.bas, or BBS_PORT of the environment, which the board gets too
BBS_PORT = int(os.environ.get("BBS_PORT", "2323"))
# The board's port for SSH, or BBS_SSH_PORT
SSH_PORT = int(os.environ.get("BBS_SSH_PORT", "2222"))
WINDOW = 8192                           # the bytes held for a side that reads slowly
# The program with lines that change its settings, and then the RUN.
# places.py tells what an @NAME is.
LOAD_SCREEN = 'IP "10.0.0.9"\rLOAD "/BBS/SERVER"\r'
LOAD = LOAD_SCREEN + "@SET SCRN = 0\r"  # the log printed, with no screen
KEYS = LOAD + "RUN\r"
CLIENT_LOAD = 'IP "10.0.0.9"\rLOAD "/BBS/CLIENT"\r'
# The client that calls the bridge, which passes the call on
CLIENT_KEYS = CLIENT_LOAD + '@SET HOST$ = "10.0.0.2"\rRUN\r'
NEXYS = "HIMEM = 0x4DC00\r"              # the memory of a Nexys4DDR
SCREEN = 0xFFFF0000                     # 32 rows of 80 words, a character in bits 7..0
V_SBOT = 0xFFFFE849                     # BASIC's heap, from its bottom ...
V_STOP = 0xFFFFE84A                     # ... to the word after its top (basic/INTERNALS.md)
HOLE = 0xFFFFFFFF                       # the back word of the room that a sweep left


def read_screen(link: Link) -> List[str]:
    """The 32 rows of the screen, without the blanks at their ends. The link
    reads it only while the program is paused."""
    was = link.read_word(CONTROL)
    link.control(was | PAUSE)
    try:
        words = link.read(SCREEN, 32 * 80)
    finally:
        link.control(was)
    text = bytes(w & 0xFF or 32 for w in words).decode("latin-1")
    return [text[k:k + 80].rstrip() for k in range(0, len(text), 80)]


def holes(link: Link) -> int:
    """The words of the holes in BASIC's heap: the room above a pinned block,
    a channel's, that the last sweep did not fill, as a block goes there only
    when it fits exactly or leaves 2 words. How much is left depends on the
    strings that were live, and so on when the sweep came."""
    was = link.read_word(CONTROL)
    link.control(was | PAUSE)
    try:
        bottom, top = link.read_word(V_SBOT), link.read_word(V_STOP)
        heap = link.read(bottom, top - bottom)
    finally:
        link.control(was)
    words, end = 0, top                 # a block: its characters, its length, its back word
    while end - bottom >= 2:
        size = heap[end - bottom - 2] + 2
        if heap[end - bottom - 1] == HOLE:
            words += size
        end -= size
    return words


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


class Outgoing(Passage):
    """A connection that the board opens, passed on to the address target. The
    board gets a RST when no one listens there."""

    def __init__(self, target: Tuple[str, int]) -> None:
        self.target = target

    def on_syn(self, c: Conn, s: Segment) -> bool:
        if hasattr(self, "sock"):       # the SYN again
            return not self.over
        try:
            sock = socket.create_connection(self.target, timeout=5)
        except OSError:
            self.over, self.sock = True, socket.socket()
            self.sock.close()
            c.state = "CLOSED"
            c.peer.refuse(s)
            return False
        super().__init__(sock)
        return True


class Addressed(Conn):
    """A connection that the peer opens from another address than PEER_IP."""

    ip = PEER_IP

    def segment(self, flags: int, seq: int, data: bytes = b"", ack: Optional[int] = None,
                win: Optional[int] = None, options: bytes = b"", bad: bool = False) -> None:
        """As Conn's, with the checksums of the address ip."""
        tcp = bytearray(tcp_payload(self.board_ip, self.pport, self.bport, seq,
                                    self.rcv_nxt if ack is None else ack, flags,
                                    self.window if win is None else win, data, options))
        tcp[16:18] = b"\0\0"
        c = csum(self.ip + self.board_ip + struct.pack(">BBH", 0, 6, len(tcp)) + tcp)
        tcp[16:18] = struct.pack(">H", c ^ 0x5555 if bad else c)
        self.peer.ident = (self.peer.ident + 1) & 0xFFFF
        frame = bytearray(ip_frame(self.board_mac, self.board_ip, 6, bytes(tcp), self.peer.ident))
        frame[26:30] = self.ip
        frame[24:26] = b"\0\0"
        frame[24:26] = struct.pack(">H", csum(bytes(frame[14:34])))
        self.peer.to_emu(bytes(frame))


class Peers(Peer):
    """The peer, which also answers for the addresses that its connections
    are opened from: ARP for them, and the segments to them."""

    def __init__(self) -> None:
        super().__init__()
        self.others: Set[bytes] = set()

    def connect(self, port: int, script: Script, ip: bytes = PEER_IP) -> Conn:
        c = Addressed.opening(self, port, self.next_port, script)
        c.ip = ip
        if ip != PEER_IP:
            self.others.add(ip)
        self.next_port += 1
        self.conns.append(c)
        self.by_ports[(port, c.pport)] = c
        c.tick(time.monotonic())
        return c

    def from_emu(self, f: bytes) -> None:
        kind, ip = f[12:14], f[38:42] if f[12:14] == b"\x08\x06" else f[30:34]
        if ip not in self.others:
            super().from_emu(f)
        elif kind == b"\x08\x06" and f[20:22] == b"\x00\x01":
            self.arps.append(ip)
            self.to_emu(f[6:12] + PEER_MAC + b"\x08\x06" + bytes.fromhex("0001080006040002")
                        + PEER_MAC + ip + f[22:28] + f[28:32])
        elif kind == b"\x08\x00" and f[23] == 6:
            s = Segment(f, time.monotonic())
            self.frames.append((s.when, f))
            c = self.by_ports.get((s.sport, s.dport))
            if c is not None and not (c.state == "CLOSED" and s.flags & SYN):
                c.take(s)


class Bbs:
    """niceemu with the card's image card, or none for "", and its console's input keys,
    and the ports of the PC for its callers, of telnet and of SSH: a free one for 0."""

    host = "127.0.0.1"                  # where a caller connects
    caller = "10.0.0.2"                 # and what the board sees
    source = SOURCE                     # the program, whose places the keys name
    rom = ROM

    def __init__(self, card: str, port: int = 0, keys: str = KEYS, window: bool = False,
                 ssh_port: int = 0) -> None:
        self.server = socket.create_server(("127.0.0.1", port))
        self.port: int = self.server.getsockname()[1]
        try:
            self.ssh_server = socket.create_server(("127.0.0.1", ssh_port))
        except OSError:
            self.server.close()
            raise
        self.ssh_port: int = self.ssh_server.getsockname()[1]
        self.peer = Peers()
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
            s.bind(("127.0.0.1", 0))
            self.peer.emu_port = s.getsockname()[1]
        self.console = ""               # what the board printed
        self.input = tempfile.NamedTemporaryFile("w", suffix=".keys")
        self.input.write(numbered(keys, self.source))
        self.input.flush()
        self.echo = False               # whether the console goes to stdout too
        self.start([*(["--sd0", card] if card else []),
                    "--eth-udp", f"127.0.0.1:{self.peer.emu_port}",
                    "--eth-peer", f"127.0.0.1:{self.peer.port}", self.rom], window)
        for target in (self.peer.run, self.read):
            threading.Thread(target=target, daemon=True).start()
        for server, board_port in ((self.server, BBS_PORT), (self.ssh_server, SSH_PORT)):
            threading.Thread(target=self.accept, args=(server, board_port), daemon=True).start()

    def start(self, args: List[str], window: bool) -> None:
        """niceemu, with its console's input from the file."""
        program = [WINDOWED, "--window"] if window else [NICEEMU]
        self.emu = subprocess.Popen([*program, "-i", self.input.name, *args],
                                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT)

    def accept(self, server: socket.socket, port: int) -> None:
        """Passes each connection to server on to the board's port."""
        while True:
            try:
                sock, _ = server.accept()
            except OSError:             # the server's socket is closed
                return
            self.connect(Passage(sock), port=port)

    def connect(self, script: Script, ip: str = caller, port: int = BBS_PORT) -> Conn:
        """A caller with a Script of its own, for what no real stack does,
        from the address ip."""
        with self.peer.lock:
            return self.peer.connect(port, script, socket.inet_aton(ip))

    def read(self) -> None:
        out: Optional[IO[bytes]] = self.emu.stdout
        assert out is not None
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
        self.ssh_server.close()
        self.emu.terminate()
        self.emu.wait()
        self.peer.stop = True
        self.input.close()

    def __enter__(self) -> "Bbs":
        return self

    def __exit__(self, *_: object) -> None:
        self.close()


class LinkedBbs(Bbs):
    """The same on niceemu's debug link, which takes keys during a run and
    reads the screen. Its window is on SDL's dummy driver, so it needs no
    display."""

    def start(self, args: List[str], window: bool) -> None:
        env = dict(os.environ, SDL_VIDEODRIVER="dummy", SDL_AUDIODRIVER="dummy")
        self.emu = subprocess.Popen([WINDOWED, "--window", "--link", "0", *args], env=env,
                                    stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
        assert self.emu.stderr is not None
        line = self.emu.stderr.readline().decode()
        found = re.search(r"port (\d+)", line)
        if not found:
            raise RuntimeError("niceemu: " + line)
        self.lock = threading.Lock()    # one thread at a time on the link
        self.link = Link(Tcp(int(found[1])))
        self.link.control(RAM)          # it starts held
        self.input.seek(0)
        with open(self.input.name, encoding="utf-8", newline="") as f:
            keys = f.read()
        threading.Thread(target=self.type, args=(keys,), daemon=True).start()

    def type(self, keys: str) -> None:
        for k in range(0, len(keys), 16):
            with self.lock:
                self.link.send_console(keys[k:k + 16].encode("latin-1"), timeout=20)

    def read(self) -> None:
        while not self.peer.stop:
            with self.lock:
                try:
                    self.link.poll(0.005)
                except Exception:       # niceemu ended
                    return
                self.console += self.link.take_console().decode("latin-1").replace("\r", "")
            time.sleep(0.002)

    def screen(self) -> List[str]:
        with self.lock:
            return read_screen(self.link)

    def holes(self) -> int:
        with self.lock:
            return holes(self.link)


class Client(Bbs):
    """niceemu with the client, whose calls to port 2323 or 2222 of 10.0.0.2 go to
    target, or those to 2222 to ssh_target."""

    source = CLIENT

    def __init__(self, card: str, target: Tuple[str, int], keys: str = CLIENT_KEYS, window: bool = False,
                 rom: str = ROM, ssh_target: Optional[Tuple[str, int]] = None) -> None:
        self.targets = {BBS_PORT: target, SSH_PORT: ssh_target or target}
        self.rom = rom
        super().__init__(card, keys=keys, window=window)

    def start(self, args: List[str], window: bool) -> None:
        self.peer.listen(BBS_PORT, lambda: Outgoing(self.targets[BBS_PORT]))
        self.peer.listen(SSH_PORT, lambda: Outgoing(self.targets[SSH_PORT]))
        super().start(args, window)


class LinkedClient(Client, LinkedBbs):
    """The same on the debug link, for its keys and its screen."""


def main(argv: Optional[List[str]] = None) -> None:
    p = argparse.ArgumentParser(description="Run the BBS in niceemu, on a TCP port of the PC.")
    p.add_argument("--port", type=int, default=BBS_PORT, help="the PC's port (default 2323)")
    p.add_argument("--ssh-port", type=int, default=SSH_PORT, help="the PC's port for SSH (default 2222)")
    p.add_argument("card", help="the card's image, with NICE/BBS/SERVER.BAS")
    p.add_argument("--window", action="store_true", help="show the sysop's screen in niceemu's window")
    p.add_argument("--call", metavar="[HOST:]PORT", help="run the client in niceemu's window, and pass its calls on")
    args = p.parse_args(argv)
    if (args.window or args.call) and not os.path.exists(WINDOWED):
        sys.exit(f"no {WINDOWED}: 'make emu' builds it")
    if args.call:
        host, _, port = args.call.rpartition(":")
        host = host or "127.0.0.1"
        with Client(args.card, (host, int(port)), window=True, ssh_target=(host, args.ssh_port)) as client:
            try:
                client.emu.wait()
            except KeyboardInterrupt:
                print()
        return
    try:
        bbs = Bbs(args.card, args.port, LOAD_SCREEN + "RUN\r" if args.window else KEYS, args.window,
                  args.ssh_port)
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
