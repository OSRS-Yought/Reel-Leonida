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
-- Stand-ins for the game. TEST lets a test file set them up and look at what happened.
local TEST = { emitted = {}, last = {}, subs = {}, logs = {}, native = {}, failed = 0,
    storage = {}, blob = { gen = 0, payload = nil, err = nil }, blob_set = nil, now = 1797000000 }
local vise
vise = {
    log = function(s) table.insert(TEST.logs, tostring(s)) end,
    native = {
        handle_valid = function(h)
            return type(h) == "string" and #h == 16 and h ~= string.rep("\0", 16)
        end,
        available = function() return true end,
        -- Raises unless the test supplied TEST.native[name], like a native this build lacks.
        call = function(name, sig, ...)
            local fn = TEST.native[name]
            if fn == nil then error("native not available in test: " .. tostring(name)) end
            return fn(...)
        end,
        resolve = function(name) return if TEST.native[name] ~= nil then name else nil end,
    },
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
    time = { now = function() return TEST.now end },
    -- vise.storage: one table for every playthrough.
    storage = {
        get = function(key) return TEST.storage[key] end,
        set = function(key, value) TEST.storage[key] = value; return true end,
    },
    -- vise.gameui.save_get/save_set: TEST.blob = { gen, payload, err }. gen == false means
    -- the blob API is not there. TEST.blob_set, when set, is what save_set answers.
    gameui = {
        save_get = function(_name)
            if TEST.blob.gen == false then return false, TEST.blob.err or "unavailable" end
            return TEST.blob.gen, TEST.blob.payload, TEST.blob.err
        end,
        save_set = function(_name, gen, payload)
            if TEST.blob_set ~= nil then return TEST.blob_set[1], TEST.blob_set[2] end
            if TEST.blob.gen == false then return false, "unavailable" end
            if gen ~= TEST.blob.gen then return false, "not_found" end
            TEST.blob.payload = payload
            return true
        end,
    },
}
function TEST.fire(name, payload)
    for _, fn in TEST.subs[name] or {} do fn(payload) end
end
-- How many log lines contain this text (plain, not a pattern).
function TEST.log_count(text)
    local n = 0
    for _, line in TEST.logs do
        if string.find(line, text, 1, true) then n += 1 end
    end
    return n
end
-- Counts a failed check; the file exits non-zero at the end if there were any.
local function check(cond, what)
    if not cond then
        TEST.failed += 1
        print("FAIL " .. tostring(what))
    end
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
    bundle = ("".join(parts) + f"do\n{test.read_text(encoding='utf-8')}\nend\n"
              + f'if TEST.failed > 0 then error("{test.name}: " .. TEST.failed .. " check(s) failed") end\n'
              + f'print("ok {test.name}")\n')
    with tempfile.NamedTemporaryFile("w", suffix=".luau", delete=False, encoding="utf-8") as f:
        f.write(bundle)
    result = subprocess.run([luau, f.name])
    pathlib.Path(f.name).unlink()
    status = status or result.returncode
sys.exit(status)
