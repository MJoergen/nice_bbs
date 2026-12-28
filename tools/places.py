#!/usr/bin/env python3
"""Places in src/server.bas by name, for the lines that a test types after the LOAD.
The client, src/client.bas, has places of its own, in CLIENT_AFTER.

A key line "@NAME statements" gets a number at the place NAME. In AFTER it
is a new line behind the one that starts with the text, where up to 9 lines
fit, and in REPLACE it takes the place of that one. So no test has a line
number, and "make renumber" changes none of them.

Usage: tools/places.py README.md PLAN.md

This writes the line numbers of the README's settings as the program has them,
and the lines of each layer in the table of PLAN.md.
"""

import os
import re
import sys
from typing import Dict, List, Match, Tuple

SRC = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "src")
SOURCE = os.path.join(SRC, "server.bas")
CLIENT = os.path.join(SRC, "client.bas")
AFTER = {
    "SET": "IDLE = ",                           # a setting, after all of them
    "START": "TRAP ",                           # before the store is read
    "READY": "PROCSTARTHASH: PROCSTARTLOG",     # after that, before the main loop
    "ROUND": "PROCSAVELOG(WT)",                 # at the end of each round of the loop
    "LINE": 'A$ = LN$(N): LN$(N) = ""',         # a line of a caller, A$, before its use
    "COMMAND": 'LA$(N) = C$',                   # a command more, C$, before the others
    "BODY": 'IF C$ = "/A" THEN PROCDROP(N)',    # a line of a body more, C$
    "BODYLINE": "IF BN(N) >= BMAX THEN ENDPROC",  # the same before it is kept
    "SHA": "DEF FNSHA(",                        # in the compiled function
}
CLIENT_AFTER = {
    "SET": "LMAX = ",                           # a setting, after all of them
    "KEY": "DEF PROCKEY(K)",                    # a key, K, before its use
    "OVER": "LOOP UNTIL DONE",                  # after the end of the call
}
REPLACE = {
    "EMAX": "EMAX = ",                          # the errors that start the server again
    "MAIN": "REM ## The main loop",             # the main loop
    "SCAN": 'F$ = DIR$("", FNWALL$)',           # the look for a forum's file
    "LIST": 'F$ = DIR$("", FORUM$)',           # the look for the forums' list
    "SEEN": 'F$ = DIR$("", SEEN$)',             # the look for the marks
    "FORUMS": 'IF FAIL = 0 AND F$ <> "" THEN DOPEN#1, FORUM$',
    "ADDRESS": "A = PEEK(0xFFFFFFB0)",          # the board's address
    "COMPILE": "COMPILE FNSHA",
}


def program(source: str = SOURCE) -> List[Tuple[int, str]]:
    """The lines of the source, each a number and its text."""
    with open(source, encoding="ascii") as f:
        lines = [line.split(None, 1) for line in f if line.strip()]
    return [(int(line[0]), line[1].rstrip("\n") if len(line) > 1 else "") for line in lines]


def find(text: str, source: str = SOURCE) -> Tuple[int, int]:
    """The number of the only line that starts with text, and the next one's."""
    lines = program(source)
    found = [k for k, (_, line) in enumerate(lines) if line.startswith(text)]
    if len(found) != 1:
        raise ValueError(f"{len(found)} lines of {source} start with: {text}")
    return lines[found[0]][0], lines[found[0] + 1][0]


def numbered(keys: str, source: str = SOURCE) -> str:
    """The keys with a number in place of each @NAME, a place in source."""
    used: Dict[str, int] = {}
    after_of, replace = (CLIENT_AFTER, {}) if source == CLIENT else (AFTER, REPLACE)

    def number(match: Match[str]) -> str:
        name = match[1]
        if name in replace:
            return f"{find(replace[name], source)[0]} "
        line, after = find(after_of[name], source)
        used[name] = used.get(name, line) + 1
        if used[name] >= after:
            raise ValueError(f"no room for another line at {name}")
        return f"{used[name]} "

    return re.sub(r"(?:^|(?<=\r))@(\w+) ", number, keys)


def readme(text: str) -> str:
    """The README with the numbers of the settings' lines: in its table, whose
    rows start "| LINE | `NAME`,", and in the example, "    LINE NAME = "."""
    def number(match: Match[str]) -> str:
        found = [str(n) for n, line in program() if line.startswith(match[2] + " = ")]
        if not found:
            raise ValueError(f"no line of {SOURCE} starts with {match[2]} = ")
        return match[0].replace(match[1], found[0], 1)

    text = re.sub(r"^\| (\d+) \| `([A-Z]+\$?)`", number, text, flags=re.M)
    return re.sub(r"^    (\d+) ([A-Z]+\$?) = ", number, text, flags=re.M)


def layers(text: str) -> str:
    """The plan with the first and the last line of each layer, in the rows of
    the table of its section Layers, "| FIRST–LAST |". A layer starts at the
    first line of the program, and at each REM ###."""
    lines = program()
    starts = [k for k, (_, line) in enumerate(lines) if k == 0 or line.startswith("REM ### ")]
    ranges = iter(f"{lines[k][0]}–{lines[end - 1][0]}" for k, end in zip(starts, starts[1:] + [len(lines)]))
    head, rest = text.split("\n### Layers\n", 1)
    section, tail = re.split(r"(?=^#)", rest, maxsplit=1, flags=re.M)
    rows = re.findall(r"^\| \d+–\d+ \|", section, flags=re.M)
    if len(rows) != len(starts):
        raise ValueError(f"the table of layers has {len(rows)} rows, and {SOURCE} {len(starts)} layers")
    section = re.sub(r"^\| \d+–\d+ \|", lambda _: f"| {next(ranges)} |", section, flags=re.M)
    return head + "\n### Layers\n" + section + tail


def main() -> None:
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    for path, write in zip(sys.argv[1:], (readme, layers)):
        with open(path, encoding="utf-8") as f:
            text = write(f.read())
        with open(path, "w", encoding="utf-8") as f:
            f.write(text)


if __name__ == "__main__":
    main()
