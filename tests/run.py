"""Runs tests/run_tests.lua against the mod under Lua 5.1, Lua 5.4 and LuaJIT 2.1.

Needs Python 3 and lupa (pip install lupa). Usage: python tests/run.py [path to the mod folder]
"""
import importlib
import os
import sys

here = os.path.dirname(os.path.abspath(__file__))
root = os.path.abspath(sys.argv[1]) if len(sys.argv) > 1 else os.path.join(here, "..", "better_track_planner")
tests = open(os.path.join(here, "run_tests.lua"), encoding="utf-8").read()
bad = 0
for name in ["lua51", "lua54", "luajit21"]:
    m = importlib.import_module("lupa." + name)
    lua = m.LuaRuntime(unpack_returned_tuples=True)
    lua.globals().MOD_ROOT = root.replace("\\", "/")
    print("==", name, lua.eval("_VERSION"))
    try:
        r = lua.execute(tests)
        bad += int(r or 0)
    except Exception as e:
        bad += 1
        print("ERROR", e)
sys.exit(1 if bad else 0)
