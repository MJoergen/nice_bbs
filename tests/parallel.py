#!/usr/bin/env python3
"""Run the tests of test_bbs.py, several at a time.

Usage: tests/parallel.py CARD JOBS [Class | Class.test ...]

Each test is a run of test_bbs.py of its own, with its own copy of CARD, its
own niceemu, which takes a whole core of the PC, and a free port. The tests
in ALONE measure time, and run one by one after the others. Those in SPLIT
have cases, whose parts run side by side. The slowest of the last run, whose
times are in TIMES, start first.
"""

import json
import os
import subprocess
import sys
import time
import unittest
from concurrent.futures import ThreadPoolExecutor, as_completed
from typing import Iterator, List, Tuple

import test_bbs

PROGRAM = os.path.abspath(test_bbs.__file__)
ALONE = {"TestCallers.test_who", "TestLogin.test_wrong", "TestLogin.test_others_meanwhile",
         "TestQueue.test_stuck", "TestQueue.test_last_words", "TestSysop.test_new_password"}
# The parts of a test's cases, at about 15 s each
SPLIT = {"TestStore.test_damaged": 5, "TestUsers.test_damaged": 5, "TestForums.test_damaged_list": 4,
         "TestForums.test_list": 3}
SLOWEST = 5                             # how many are listed at the end
TIMES = os.path.join(os.path.dirname(PROGRAM), "..", "build", "times.json")


def names(suite: unittest.TestSuite) -> Iterator[str]:
    for test in suite:
        if isinstance(test, unittest.TestSuite):
            yield from names(test)
        else:
            yield ".".join(test.id().split(".")[-2:])


def run(card: str, name: str) -> Tuple[str, bool, float, str]:
    """The test's name, whether it passed, its seconds, and what it printed.
    A part has its number behind the name, as in TestStore.test_damaged 2/5."""
    start = time.monotonic()
    test, _, piece = name.partition(" ")
    env = dict(os.environ, PART=piece) if piece else None
    res = subprocess.run([sys.executable, PROGRAM, card, test], stdin=subprocess.DEVNULL,
                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=env)
    return name, res.returncode == 0, time.monotonic() - start, res.stdout.decode(errors="replace")


def main() -> None:
    if len(sys.argv) < 3 or not sys.argv[2].isdigit() or int(sys.argv[2]) < 1:
        sys.exit(__doc__)
    card, jobs, wanted = sys.argv[1], int(sys.argv[2]), sys.argv[3:]
    loader = unittest.TestLoader()
    suite = loader.loadTestsFromNames(wanted, test_bbs) if wanted else loader.loadTestsFromModule(test_bbs)
    if loader.errors:
        sys.exit("\n".join(loader.errors))
    tests = list(dict.fromkeys(names(suite)))
    if not tests:
        sys.exit("parallel.py: there are no such tests")
    every = set(names(loader.loadTestsFromModule(test_bbs)))
    if (ALONE | set(SPLIT)) - every:
        sys.exit(f"parallel.py: ALONE or SPLIT has tests that are not there: {(ALONE | set(SPLIT)) - every}")
    tests = [f"{t} {k}/{SPLIT[t]}" if t in SPLIT else t for t in tests for k in range(1, SPLIT.get(t, 1) + 1)]
    try:
        with open(TIMES) as f:
            times = json.load(f)
    except (OSError, ValueError):
        times = {}

    start = time.monotonic()
    done: List[Tuple[str, bool, float, str]] = []
    for group, workers in (([t for t in tests if t not in ALONE], jobs), ([t for t in tests if t in ALONE], 1)):
        group.sort(key=lambda name: -times.get(name, 0))
        with ThreadPoolExecutor(workers) as pool:
            for future in as_completed([pool.submit(run, card, name) for name in group]):
                name, passed, seconds, out = future.result()
                done.append((name, passed, seconds, out))
                print(f"{len(done):3}/{len(tests)} {'ok  ' if passed else 'FAIL'} {seconds:5.0f} s  {name}", flush=True)
                for line in out.splitlines():
                    if line.startswith("free words"):
                        print(" " * 12 + line.rstrip("."), flush=True)

    times.update({name: round(seconds, 1) for name, passed, seconds, _ in done if passed})
    os.makedirs(os.path.dirname(TIMES), exist_ok=True)
    with open(TIMES, "w") as f:
        json.dump(times, f, indent=0, sort_keys=True)
    failed = sorted(result for result in done if not result[1])
    for name, _, _, out in failed:
        print(f"\n{'=' * 70}\n{name}\n{out}")
    print("\nThe slowest: " + ", ".join(f"{name} {seconds:.0f} s" for name, _, seconds, _ in
                                        sorted(done, key=lambda result: -result[2])[:SLOWEST]))
    print(f"Ran {len(done)} tests in {time.monotonic() - start:.0f} s, {jobs} at a time")
    if failed:
        sys.exit("FAILED: " + " ".join(result[0] for result in failed))
    print("OK")


if __name__ == "__main__":
    main()
