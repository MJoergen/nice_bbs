#!/usr/bin/env python3
"""Write a BASIC program as LIST shows it.

Usage: tools/format.py [--renumber] CARD FILE

BASIC does it, in niceemu: its SAVE writes the text of LIST, with the
indent, no colors, and with LISTO 7 an empty line before each section,
which takes NiceMon V3.4. A LOAD passes over those. CARD is the image that "make card" makes, of which
a copy is used. FILE is written only when it changes, and is kept when
BASIC does not take one of its lines.

With --renumber, BASIC numbers the lines from 10000 in steps of 10 first. A
line that starts with REM ## gets the next multiple of 100, and one with
REM ### of 1000.
"""

import os
import re
import shutil
import subprocess
import sys
import tempfile

from bridge import NICEEMU, ROM

KEYS = 'LISTO 7\rLOAD "IN"\r{}SAVE "OUT"\rHALT\r'
RENUMBER = "RENUMBER 10000, 10\r"


def listed(card: str, path: str, renumber: bool = False) -> str:
    """The program at path, as LIST shows it."""
    with tempfile.TemporaryDirectory() as tmp:
        img = shutil.copy(card, os.path.join(tmp, "card.img"))
        keys, out = os.path.join(tmp, "keys"), os.path.join(tmp, "out")
        with open(keys, "w") as f:
            f.write(KEYS.format(RENUMBER if renumber else ""))
        subprocess.run(["mcopy", "-i", img, path, "::NICE/IN.BAS"], check=True)
        res = subprocess.run([NICEEMU, "-i", keys, "--sd0", img, ROM],
                             capture_output=True, timeout=60)
        subprocess.run(["mcopy", "-i", img, "::NICE/OUT.BAS", out], check=True)
        with open(out, encoding="ascii") as f:
            text = f.read()
    with open(path, encoding="ascii") as f:
        before = re.findall(r"^\s*(\d+)", f.read(), re.M)
    after = re.findall(r"^\s*(\d+)", text, re.M)
    if len(after) != len(before) if renumber else after != before:
        sys.exit(f"format.py: BASIC did not take every line of {path}, in order:\n"
                 + res.stdout.decode("latin-1").replace("\r", ""))
    return text


def main() -> None:
    args = sys.argv[1:]
    renumber = args[:1] == ["--renumber"]
    if len(args) != 2 + renumber:
        sys.exit(__doc__)
    card, path = args[-2:]
    text = listed(card, path, renumber)
    with open(path, encoding="ascii") as f:
        if f.read() == text:
            return
    with open(path, "w", encoding="ascii") as f:
        f.write(text)
    print(f"{path} is written as LIST shows it")


if __name__ == "__main__":
    main()
