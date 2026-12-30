#!/usr/bin/env python3
"""Put a new host key for SSH on the board's card, as NICE/SSH/HOSTKEY.

Usage: tools/hostkey.py --eth IP | --port DEVICE | --tcp PORT

The link is as NiceMonMEGA65's nicemon.py takes it. ssh-keygen makes the key,
Ed25519 with no passphrase. The callers know the board by it, so a card that
has one keeps it, and the tool fails. The PC keeps no copy. It prints the
fingerprint, which a caller sees at the first call.
"""

import os
import re
import subprocess
import sys
import tempfile
from typing import List

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
NICEMON = os.path.abspath(os.environ.get("NICEMON", os.path.join(REPO, "..", "NiceMonMEGA65")))
FOLDER, NAME = "SSH", "HOSTKEY"


def sd(link: List[str], *args: str) -> str:
    """What nicemon.py sd prints. Ends the program when it fails."""
    res = subprocess.run([sys.executable, os.path.join(NICEMON, "tools", "nicemon.py"), "sd", *link, *args],
                         capture_output=True, text=True)
    if res.returncode:
        sys.exit("hostkey.py: " + (res.stderr.strip() or f"nicemon.py sd {args[0]} failed"))
    return res.stdout


def main() -> None:
    link = sys.argv[1:]
    if len(link) != 2 or link[0] not in ("--eth", "--port", "--tcp"):
        sys.exit(__doc__)
    sd(link, "mkdir", FOLDER)           # which leaves one that is there as it is
    listing = sd(link, "ls", FOLDER)
    if not re.search(r"^Files: \d+", listing, re.M):
        sys.exit("hostkey.py: the folder's list is not whole: " + listing)
    if re.search(rf"^{NAME}\s", listing, re.M | re.I):
        sys.exit(f"hostkey.py: the card has a NICE/{FOLDER}/{NAME} already, which stays as it is")
    with tempfile.TemporaryDirectory() as tmp:
        key = os.path.join(tmp, NAME)
        # The comment would else have the names of the user and the PC
        subprocess.run(["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-C", "nice_bbs", "-f", key], check=True)
        sd(link, "put", key, f"{FOLDER}/{NAME}")
        print(subprocess.run(["ssh-keygen", "-l", "-f", key + ".pub"], check=True,
                             capture_output=True, text=True).stdout.split()[1])


if __name__ == "__main__":
    main()
