#!/usr/bin/env python3
"""Run the tests of test_bbs.py, test_client.py, and test_ssh.py, several at a time.

Usage: tests/parallel.py CARD JOBS [Class | Class.test ...]

Each test is a run of its file of its own, with its own copy of CARD, its
own niceemu, which takes a whole core of the PC, and a free port. At most two
fifths of JOBS are those in WINDOWED. The tests in ALONE measure time, and run
one by one after the others. Those in SPLIT have cases, whose parts run side
by side. The slowest of the last run, whose times are in TIMES, start first.
"""

import json
import os
import subprocess
import sys
import time
import unittest
from concurrent.futures import ThreadPoolExecutor, as_completed
from typing import Dict, Iterator, List, Tuple

import test_bbs
import test_client
import test_ssh

MODULES = (test_bbs, test_client, test_ssh)
HERE = os.path.dirname(os.path.abspath(__file__))
ALONE = {"TestCallers.test_who", "TestLogin.test_wrong", "TestLogin.test_others_meanwhile",
         "TestQueue.test_stuck", "TestQueue.test_last_words", "TestSysop.test_new_password"}
# An emulator with a window takes two cores, so few of them run at once
WINDOWED = ("TestSysop.", *(f"{name}." for name in vars(test_client) if name.startswith("Test")))
# The parts of a test's cases, at about 15 s each
SPLIT = {"TestStore.test_damaged": 5, "TestUsers.test_damaged": 5, "TestForums.test_damaged_list": 4,
         "TestForums.test_list": 3, "TestPorts.test_ports": 4}
SLOWEST = 5                             # how many are listed at the end
TIMES = os.path.join(HERE, "..", "build", "times.json")


def names(suite: unittest.TestSuite) -> Iterator[str]:
    for test in suite:
        if isinstance(test, unittest.TestSuite):
            yield from names(test)
        else:
            yield ".".join(test.id().split(".")[-2:])


def every() -> Dict[str, str]:
    """Each test's name, and the file that it is in."""
    loader = unittest.TestLoader()
    found = {name: os.path.abspath(str(m.__file__)) for m in MODULES for name in names(loader.loadTestsFromModule(m))}
    if loader.errors:
        sys.exit("\n".join(loader.errors))
    return found


def run(card: str, program: str, name: str) -> Tuple[str, bool, float, str]:
    """The test's name, whether it passed, its seconds, and what it printed.
    A part has its number behind the name, as in TestStore.test_damaged 2/5."""
    start = time.monotonic()
    test, _, piece = name.partition(" ")
    env = dict(os.environ, PART=piece) if piece else None
    res = subprocess.run([sys.executable, program, card, test], stdin=subprocess.DEVNULL,
                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=env)
    return name, res.returncode == 0, time.monotonic() - start, res.stdout.decode(errors="replace")


def main() -> None:
    if len(sys.argv) < 3 or not sys.argv[2].isdigit() or int(sys.argv[2]) < 1:
        sys.exit(__doc__)
    card, jobs, wanted = sys.argv[1], int(sys.argv[2]), sys.argv[3:]
    programs = every()
    tests = [t for t in programs if not wanted or t in wanted or t.split(".")[0] in wanted]
    if unknown := [w for w in wanted if not any(t == w or t.startswith(w + ".") for t in tests)]:
        sys.exit("parallel.py: there are no such tests: " + " ".join(unknown))
    if (ALONE | set(SPLIT)) - set(programs):
        sys.exit("parallel.py: ALONE or SPLIT has tests that are not there: "
                 + " ".join((ALONE | set(SPLIT)) - set(programs)))
    tests = [f"{t} {k}/{SPLIT[t]}" if t in SPLIT else t for t in tests for k in range(1, SPLIT.get(t, 1) + 1)]
    try:
        with open(TIMES) as f:
            times = json.load(f)
    except (OSError, ValueError):
        times = {}

    start = time.monotonic()
    done: List[Tuple[str, bool, float, str]] = []
    alone = [t for t in tests if t in ALONE]
    windowed = [t for t in tests if t not in ALONE and t.startswith(WINDOWED)]
    others = [t for t in tests if t not in ALONE and t not in windowed]
    few = max(1, jobs * 2 // 5)         # and the others get the rest, or all with no windowed ones
    if jobs == 1:
        pools = [(windowed + others, 1)]
    else:
        pools = [(windowed, few), (others, jobs - few if windowed else jobs)]
    for groups in (pools, [(alone, 1)]):
        executors, futures = [], []
        for group, workers in groups:
            group.sort(key=lambda name: -times.get(name, 0))
            executors.append(ThreadPoolExecutor(workers))
            futures += [executors[-1].submit(run, card, programs[name.partition(" ")[0]], name) for name in group]
        for future in as_completed(futures):
            name, passed, seconds, out = future.result()
            done.append((name, passed, seconds, out))
            print(f"{len(done):3}/{len(tests)} {'ok  ' if passed else 'FAIL'} {seconds:5.0f} s  {name}", flush=True)
            for line in out.splitlines():
                if line.startswith("free words"):
                    print(" " * 12 + line.rstrip("."), flush=True)
            if not passed:
                print(f"{'=' * 70}\n{name}\n{out}", flush=True)
        for executor in executors:
            executor.shutdown()

    times.update({name: round(seconds, 1) for name, passed, seconds, _ in done if passed})
    os.makedirs(os.path.dirname(TIMES), exist_ok=True)
    with open(TIMES, "w") as f:
        json.dump(times, f, indent=0, sort_keys=True)
    failed = sorted(result for result in done if not result[1])
    print("\nThe slowest: " + ", ".join(f"{name} {seconds:.0f} s" for name, _, seconds, _ in
                                        sorted(done, key=lambda result: -result[2])[:SLOWEST]))
    print(f"Ran {len(done)} tests in {time.monotonic() - start:.0f} s, {jobs} at a time")
    if failed:
        sys.exit("FAILED: " + " ".join(result[0] for result in failed))
    print("OK")


if __name__ == "__main__":
    main()
