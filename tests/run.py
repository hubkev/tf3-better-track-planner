"""Runs the tests of the mod under Lua 5.1, Lua 5.4 and LuaJIT 2.1, side by side.

Every file in tests/cases is a test of its own. It runs in a fresh Lua state, after the three
files in tests/support: check.lua (the count of checks, the clock), game_api.lua (a stand-in for
the game) and tool.lua (the mod, put up as a tool, and the mouse); after.lua ends it. The test
files do not see each other.

Needs Python 3 and lupa (pip install lupa). Usage:
  python tests/run.py [mod folder] [-k part of a file name] [-j jobs] [--runtime lua51|lua54|luajit21]
"""
import argparse
import concurrent.futures
import importlib
import os
import re
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
SUPPORT = ["check.lua", "game_api.lua", "tool.lua"]
AFTER = "after.lua"
RUNTIMES = ["lua51", "lua54", "luajit21"]


def source(case_path):
    """The Lua chunk of one test: the support files, then the test. Also where each part starts."""
    parts, starts, line = [], [], 1
    for path in [os.path.join(HERE, "support", name) for name in SUPPORT] + [case_path, os.path.join(HERE, "support", AFTER)]:
        text = open(path, encoding="utf-8").read()
        if not text.endswith("\n"):
            text += "\n"
        starts.append((line, os.path.relpath(path, HERE).replace(os.sep, "/")))
        parts.append(text)
        line += text.count("\n")
    return "".join(parts), starts


def place(message, starts):
    """Line numbers of the chunk, told as file and line."""
    def one(match):
        n = int(match.group(1))
        for first, name in reversed(starts):
            if n >= first:
                return "%s:%d:" % (name, n - first + 1)
        return match.group(0)
    return re.sub(r'\[string "[^"]*"\]:(\d+):', one, message)


def run_one(runtime, case_path, root):
    """One test under one runtime, in this process. Prints what it has to say and its result."""
    chunk, starts = source(case_path)
    lua = importlib.import_module("lupa." + runtime).LuaRuntime(unpack_returned_tuples=True)
    lua.globals().MOD_ROOT = root.replace("\\", "/")
    try:
        failures, checks = lua.execute(chunk)
    except Exception as error:  # a Lua error ends the file: what was not reached counts as failed
        print("ERROR: " + place(str(error).split("\nstack traceback")[0], starts))
        failures, checks = 1, 0
    sys.stdout.flush()
    print("RESULT %d %d" % (int(failures or 0), int(checks or 0)))


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("root", nargs="?", default=os.path.join(HERE, "..", "better_track_planner"))
    parser.add_argument("-k", dest="only", default=None, help="only the files with this in their name")
    parser.add_argument("-j", dest="jobs", type=int, default=os.cpu_count() or 2, help="how many run at once")
    parser.add_argument("--runtime", action="append", choices=RUNTIMES, help="only this runtime (may be given again)")
    parser.add_argument("--one", nargs=2, metavar=("RUNTIME", "FILE"), help=argparse.SUPPRESS)
    args = parser.parse_args()
    root = os.path.abspath(args.root)
    if args.one:
        run_one(args.one[0], args.one[1], root)
        return 0

    cases = sorted(name for name in os.listdir(os.path.join(HERE, "cases")) if name.endswith(".lua"))
    if args.only:
        cases = [name for name in cases if args.only in name]
    runtimes = args.runtime or RUNTIMES
    if not cases:
        print("no test file fits")
        return 1

    def job(case, runtime):
        began = time.time()
        done = subprocess.run(
            [sys.executable, os.path.abspath(__file__), root, "--one", runtime, os.path.join(HERE, "cases", case)],
            capture_output=True, text=True, encoding="utf-8", errors="replace")
        lines = [line for line in (done.stdout + done.stderr).splitlines() if line.strip()]
        result = next((line for line in reversed(lines) if line.startswith("RESULT ")), None)
        said = [line for line in lines if not line.startswith("RESULT ")]
        if result is None:  # the runtime itself gave up
            return case, runtime, 1, 0, said + ["ERROR: no result (exit code %d)" % done.returncode], time.time() - began
        failures, checks = (int(v) for v in result.split()[1:3])
        return case, runtime, failures, checks, said, time.time() - began

    began = time.time()
    with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, args.jobs)) as pool:
        results = list(pool.map(lambda pair: job(*pair), [(case, runtime) for case in cases for runtime in runtimes]))

    failed = 0
    for case in cases:
        mine = [r for r in results if r[0] == case]
        bad = sum(r[2] for r in mine)
        failed += bad
        counts = "/".join(str(r[3]) for r in mine)
        print("%-4s %-28s %s checks, %.1f s" % ("FAIL" if bad else "ok", case[:-4], counts, max(r[5] for r in mine)))
        for r in mine:
            for line in r[4]:
                if bad or not line.startswith(" "):
                    print("       [%s] %s" % (r[1], line.strip()))
    total = sum(r[3] for r in results)
    print("%d checks in %d files under %s, %d failures, %.1f s" % (
        total, len(cases), ", ".join(runtimes), failed, time.time() - began))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
