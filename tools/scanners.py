#!/usr/bin/env python3
"""What the callers of an SSH port offer, and why NiceMon turns them away.

Usage: tools/scanners.py HOURS FILE [PORT]
       tools/scanners.py --summary FILE

Listens on PORT of this PC, 2222 by default, for a router that forwards outside
port 22 to it. It sends the version line and the lists of algorithms of NiceMon
V4.1, as the board does, keeps what the caller sends of the same, and hangs up.
No key is exchanged, so there is no login, and nothing that a caller sends is run.

FILE gets a line of JSON for each call: the time, the address, the caller's version,
its lists, and "why": what NiceMon misses in them, [] when it would go on with the
handshake, or how the call ended before the lists came. CTRL-C, a kill, or the end of
HOURS prints the summary, and so does --summary, also meanwhile.
"""

import collections
import json
import os
import signal
import socket
import struct
import sys
import threading
import time
from typing import Dict, List, Union

VERSION = b"SSH-2.0-NiceMon_V4.1 NICE-FPGA"
LISTS = ("kex", "hostkey", "cipher_in", "cipher_out", "mac_in", "mac_out", "compress_in", "compress_out")
CURVE = ("curve25519-sha256", "curve25519-sha256@libssh.org")
CHACHA = "chacha20-poly1305@openssh.com"
STRICT = "kex-strict-c-v00@openssh.com"
OFFER = (",".join(CURVE) + ",kex-strict-s-v00@openssh.com", "ssh-ed25519", CHACHA, CHACHA,
         "", "", "none", "none", "", "")
KEXINIT = 20
SLOW = 30.0                             # seconds for the whole call, as NiceMon has
MOST = 64                               # calls at once; more are closed at once
LONGEST = 35000                         # bytes of a packet, by RFC 4253

Call = Dict[str, Union[str, List[str]]]


class Ended(Exception):
    """The call ended before the lists came; the text tells how."""


def kexinit() -> bytes:
    """The packet with NiceMon's lists."""
    body = bytes([KEXINIT]) + os.urandom(16)
    for names in OFFER:
        body += struct.pack(">I", len(names)) + names.encode()
    body += bytes(5)                    # no guess follows, and the reserved number
    pad = 8 - (len(body) + 5) % 8
    pad += 8 if pad < 4 else 0
    return struct.pack(">IB", len(body) + pad + 1, pad) + body + os.urandom(pad)


def lists(packet: bytes) -> Dict[str, List[str]]:
    """The lists of a KEXINIT, whose packet has no length at its start."""
    if len(packet) < 2 or packet[1] != KEXINIT:
        raise Ended("another packet than KEXINIT")
    at, res = 18, {}
    for name in LISTS:
        size = int.from_bytes(packet[at:at + 4], "big")
        if at + 4 + size > len(packet):
            raise Ended("a damaged KEXINIT")
        text = packet[at + 4:at + 4 + size].decode("latin-1")
        res[name] = text.split(",") if text else []
        at += 4 + size
    return res


def missing(offer: Dict[str, List[str]]) -> List[str]:
    """All that NiceMon's sv_kexin (tls/ssh_common.nasm) needs, and does not find."""
    res = []
    if not set(CURVE) & set(offer["kex"]):
        res.append("curve25519-sha256")
    if STRICT not in offer["kex"]:
        res.append("strict key exchange")
    if "ssh-ed25519" not in offer["hostkey"]:
        res.append("ssh-ed25519")
    if CHACHA not in offer["cipher_in"] or CHACHA not in offer["cipher_out"]:
        res.append("chacha20-poly1305")
    if "none" not in offer["compress_in"] or "none" not in offer["compress_out"]:
        res.append("no compression")
    return res


class Caller:
    def __init__(self, s: socket.socket) -> None:
        self.s = s
        self.end = time.monotonic() + SLOW
        self.data = b""

    def more(self) -> None:
        left = self.end - time.monotonic()
        if left <= 0:
            raise Ended("too slow")
        self.s.settimeout(left)
        try:
            part = self.s.recv(4096)
        except socket.timeout:
            raise Ended("too slow") from None
        except OSError:
            raise Ended("reset") from None
        if not part:
            raise Ended("hung up")
        self.data += part

    def talk(self, call: Call) -> None:
        """Fills call with what the caller offers."""
        try:
            self.s.settimeout(SLOW)
            self.s.sendall(VERSION + b"\r\n" + kexinit())
            while b"\n" not in self.data and len(self.data) < 256:
                self.more()
            line, _, self.data = self.data.partition(b"\n")
            call["version"] = line[:255].decode("latin-1").rstrip("\r")
            if not line.startswith(b"SSH-"):
                raise Ended("no SSH")
            while len(self.data) < 4:
                self.more()
            size = int.from_bytes(self.data[:4], "big")
            if size > LONGEST:
                raise Ended("no SSH packet")
            while len(self.data) < 4 + size:
                self.more()
            offer = lists(self.data[4:4 + size])
            call.update(offer)
            call["why"] = missing(offer)
        except Ended as e:
            if "version" not in call and self.data:
                call["version"] = self.data[:255].decode("latin-1")
            call["why"] = str(e)
        except OSError:
            call["why"] = "reset"


class Listener:
    def __init__(self, path: str, port: int) -> None:
        self.path = path
        self.lock = threading.Lock()
        self.room = threading.Semaphore(MOST)
        self.server = socket.create_server(("", port))
        self.port = self.server.getsockname()[1]

    def serve(self, s: socket.socket, address: str) -> None:
        call: Call = {"time": time.strftime("%Y-%m-%d %H:%M:%S"), "address": address}
        try:
            with s:
                Caller(s).talk(call)
        finally:
            self.room.release()
        # JSON has control characters as \u00xx, so none reaches the terminal
        with self.lock, open(self.path, "a", encoding="utf-8") as f:
            f.write(json.dumps(call) + "\n")
        print(call["time"], f"{address:15}", json.dumps(call.get("version", ""))[:60], reason(call), flush=True)

    def run(self, seconds: float) -> None:
        end = time.monotonic() + seconds
        while (left := end - time.monotonic()) > 0:
            self.server.settimeout(left)
            try:
                s, (address, _) = self.server.accept()
            except socket.timeout:
                break
            if not self.room.acquire(blocking=False):
                s.close()
                continue
            threading.Thread(target=self.serve, args=(s, address), daemon=True).start()


def reason(call: Call) -> str:
    why = call["why"]
    if isinstance(why, str):
        return f"({why})"
    return "misses " + ", ".join(why) if why else "goes on"


def summary(path: str) -> str:
    with open(path, encoding="utf-8") as f:
        calls: List[Call] = [json.loads(line) for line in f]
    out = [f"{len(calls)} calls from {len({str(c['address']) for c in calls})} addresses"]

    def table(title: str, keys: List[List[str]]) -> None:
        count: Dict[str, int] = collections.Counter()
        who: Dict[str, set] = collections.defaultdict(set)
        for c, ks in zip(calls, keys):
            for k in set(ks):
                count[k] += 1
                who[k].add(c["address"])
        out.extend(["", f"{title}\n calls  addresses"])
        out.extend(f"{n:6} {len(who[k]):6}     {k}"
                   for k, n in sorted(count.items(), key=lambda i: (-i[1], i[0]))[:25])

    table("Why", [[reason(c)] for c in calls])
    table("Versions", [[json.dumps(c.get("version", ""))[:70]] for c in calls])
    short = [c for c in calls if c["why"] and isinstance(c["why"], list)]
    if short:
        calls = short
        for name in ("kex", "hostkey", "cipher_in", "mac_in"):
            table(f"Offered by those who miss something: {name}",
                  [[json.dumps(n)[1:60].rstrip('"') for n in c[name]] for c in calls])
    return "\n".join(out)


def main(argv: List[str]) -> None:
    if len(argv) == 3 and argv[1] == "--summary":
        print(summary(argv[2]))
        return
    if len(argv) not in (3, 4):
        sys.exit(__doc__)
    for sig in (signal.SIGTERM, signal.SIGHUP):
        signal.signal(sig, signal.default_int_handler)
    listener = Listener(argv[2], int(argv[3]) if len(argv) > 3 else 2222)
    print(f"listens on port {listener.port}", flush=True)
    try:
        listener.run(float(argv[1]) * 3600)
    except KeyboardInterrupt:
        pass
    listener.server.close()
    if os.path.exists(argv[2]):
        print("\n" + summary(argv[2]))


if __name__ == "__main__":
    main(sys.argv)
