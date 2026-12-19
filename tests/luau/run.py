#!/usr/bin/env python3
"""Runs tests/luau/*_test.luau outside the game.

VISE's require() loads modules from scripts/lib/. The plain `luau` program does not know
that folder, so this script puts the modules and a stand-in `vise` table into one file
and runs it. Usage: python3 tests/luau/run.py [path to luau]   (default: luau on PATH)
"""
import pathlib
import subprocess
import sys
import tempfile

root = pathlib.Path(__file__).resolve().parents[2]
lib = root / "scripts" / "lib"
luau = sys.argv[1] if len(sys.argv) > 1 else "luau"

PRELUDE = r'''
local TEST = { emitted = {}, last = {}, subs = {} }
local vise = {
    log = function(_s) end,
    native = { handle_valid = function(h)
        return type(h) == "string" and #h == 16 and h ~= string.rep("\0", 16)
    end },
    events = {
        on = function(name, fn)
            TEST.subs[name] = TEST.subs[name] or {}
            table.insert(TEST.subs[name], fn)
            return 1
        end,
        emit = function(name, payload)
            TEST.emitted[name] = (TEST.emitted[name] or 0) + 1
            TEST.last[name] = payload
            return 0
        end,
    },
}
function TEST.fire(name, payload)
    for _, fn in TEST.subs[name] or {} do fn(payload) end
end
local MODULES, LOADED = {}, {}
local function require(name)
    if LOADED[name] == nil then LOADED[name] = assert(MODULES[name], "no module " .. name)() end
    return LOADED[name]
end
'''

parts = [PRELUDE]
for path in sorted(lib.rglob("*.luau")):
    name = path.relative_to(lib).with_suffix("").as_posix()
    parts.append(f'MODULES["{name}"] = function()\n{path.read_text(encoding="utf-8")}\nend\n')

status = 0
for test in sorted(pathlib.Path(__file__).parent.glob("*_test.luau")):
    bundle = "".join(parts) + f"do\n{test.read_text(encoding='utf-8')}\nend\n"
    with tempfile.NamedTemporaryFile("w", suffix=".luau", delete=False, encoding="utf-8") as f:
        f.write(bundle)
    result = subprocess.run([luau, f.name])
    pathlib.Path(f.name).unlink()
    status = status or result.returncode
sys.exit(status)
