#!/usr/bin/env python3
"""Write a BASIC program as LIST shows it.

Usage: tools/format.py CARD FILE

BASIC does it, in niceemu: its SAVE writes the text of LIST, with the
indent and no colors. CARD is the image that "make card" makes, of which
a copy is used. FILE is written only when it changes, and is kept when
BASIC does not take one of its lines.
"""

import os
import re
import shutil
import subprocess
import sys
import tempfile

from bridge import NICEEMU, ROM

KEYS = 'LOAD "IN"\rSAVE "OUT"\rHALT\r'


def listed(card: str, path: str) -> str:
    """The program at path, as LIST shows it."""
    with tempfile.TemporaryDirectory() as tmp:
        img = shutil.copy(card, os.path.join(tmp, "card.img"))
        keys, out = os.path.join(tmp, "keys"), os.path.join(tmp, "out")
        with open(keys, "w") as f:
            f.write(KEYS)
        subprocess.run(["mcopy", "-i", img, path, "::NICE/IN.BAS"], check=True)
        res = subprocess.run([NICEEMU, "-i", keys, "--sd0", img, ROM],
                             capture_output=True, timeout=60)
        subprocess.run(["mcopy", "-i", img, "::NICE/OUT.BAS", out], check=True)
        with open(out, encoding="ascii") as f:
            text = f.read()
    with open(path, encoding="ascii") as f:
        numbers = re.findall(r"^\s*(\d+)", f.read(), re.M)
    if re.findall(r"^\s*(\d+)", text, re.M) != numbers:
        sys.exit(f"format.py: BASIC did not take every line of {path}, in order:\n"
                 + res.stdout.decode("latin-1").replace("\r", ""))
    return text


def main() -> None:
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    card, path = sys.argv[1:]
    text = listed(card, path)
    with open(path, encoding="ascii") as f:
        if f.read() == text:
            return
    with open(path, "w", encoding="ascii") as f:
        f.write(text)
    print(f"{path} is written as LIST shows it")


if __name__ == "__main__":
    main()
