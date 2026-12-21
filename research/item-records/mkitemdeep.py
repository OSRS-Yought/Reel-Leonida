#!/usr/bin/env python3
"""Writes reel_leonida_item_deep.luau: a read-only research script. For each given item key it
finds the row in the game's items / records catalogs (see mkitempeek.py) and logs the bytes behind
every pointer in the row, two levels deep, so two items can be compared. Changes nothing.
usage: mkitemdeep.py <image base hex> <item key hex> [...]"""
import sys
base = int(sys.argv[1], 16)
hashes = ", ".join("0x%08X" % int(h, 16) for h in sys.argv[2:])
print('''-- reel_leonida_item_deep.luau: RESEARCH TOOL, not part of the mod. Read-only.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
local BASE = 0x%X
local TABLES = {
    { name = "items", rva = 0x0ABB9AA8, off = 0x18, stride = 0x40 },
    { name = "records", rva = 0x0ABB75A0, off = 0x58, stride = 0x68 },
    { name = "extras", rva = 0x0ABB9AA8, off = 0x30, stride = 0x28 },
    { name = "looks", rva = 0x0ABB75A0, off = 0x110, stride = 0x30 },
}
local HASHES = { %s }
local DUMP = 0x100
local function ptr(at: number): number?
    local b = vise.memory.read(at, 8)
    if not b then return nil end
    return buffer.readu32(b, 0) + buffer.readu32(b, 4) * 4294967296
end
local function hex(b: buffer, n: number): string
    local t = table.create(n)
    for k = 0, n - 1 do t[k + 1] = string.format("%%02x", buffer.readu8(b, k)) end
    return table.concat(t)
end
local queue: { string } = {}
local function say(s: string) table.insert(queue, s) end
local function follow(tag: string, b: buffer, n: number, depth: number)
    for o = 0, n - 8, 8 do
        local lo, hi = buffer.readu32(b, o), buffer.readu32(b, o + 4)
        if hi >= 0x10 and hi < 0x7FFF and lo %% 8 == 0 then
            local at = lo + hi * 4294967296
            local d = vise.memory.read(at, DUMP)
            if d then
                local here = string.format("%%s+%%02X", tag, o)
                say(string.format("%%s -> %%X: %%s", here, at, hex(d, DUMP)))
                if depth > 1 then follow(here, d, DUMP, depth - 1) end
            end
        end
    end
end
for _, t in TABLES do
    local owner = ptr(BASE + t.rva)
    local data = if owner and owner ~= 0 then ptr(owner + t.off) else nil
    local cb = if owner and owner ~= 0 then vise.memory.read(owner + t.off + 8, 4) else nil
    local count = if cb then buffer.readu16(cb, 0) else 0
    if data and data ~= 0 then
        for _, h in HASHES do
            local lo, hi = 0, count - 1
            while lo <= hi do
                local mid = (lo + hi) // 2
                local kb = vise.memory.read(data + mid * t.stride, 4)
                if not kb then break end
                local k = buffer.readu32(kb, 0)
                if k == h then
                    local row = vise.memory.read(data + mid * t.stride, t.stride)
                    if row then
                        local tag = string.format("%%s[%%08X]", t.name, h)
                        say(tag .. ": " .. hex(row, t.stride))
                        follow(tag, row, t.stride, 2)
                    end
                    break
                elseif k < h then lo = mid + 1 else hi = mid - 1 end
            end
        end
    end
end
say("END")
local i = 1
vise.on_tick(function(_dt: number)
    for _ = 1, 6 do
        local s = queue[i]
        if not s then return end
        vise.log("[reel-deep] " .. s)
        i += 1
    end
end)''' % (base, hashes))
