#!/usr/bin/env python3
"""Writes reel_leonida_item_peek.luau: a read-only research script. It looks a list of 32-bit
hashes up in the game's four sorted item catalogs (layout from VISE core/include/vise/
item_catalog.hpp, GTA VI 1.0.2.1) and logs which are item keys. Changes nothing in the game.
usage: mkitempeek.py <image base hex> <hash hex> [...]"""
import sys
base = int(sys.argv[1], 16)
hashes = ", ".join("0x%08X" % int(h, 16) for h in sys.argv[2:])
print('''-- reel_leonida_item_peek.luau: RESEARCH TOOL, not part of the mod. Read-only.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
local BASE = 0x%X
local TABLES = {
    { name = "items", rva = 0x0ABB9AA8, off = 0x18, stride = 0x40 },
    { name = "extras", rva = 0x0ABB9AA8, off = 0x30, stride = 0x28 },
    { name = "records", rva = 0x0ABB75A0, off = 0x58, stride = 0x68 },
    { name = "looks", rva = 0x0ABB75A0, off = 0x110, stride = 0x30 },
}
local HASHES = { %s }
local function ptr(at: number): number?
    local b = vise.memory.read(at, 8)
    if not b then return nil end
    return buffer.readu32(b, 0) + buffer.readu32(b, 4) * 4294967296
end
local function key(data: number, stride: number, i: number): number?
    local b = vise.memory.read(data + i * stride, 4)
    return if b then buffer.readu32(b, 0) else nil
end
local function hex(at: number, n: number): string
    local b = vise.memory.read(at, n)
    if not b then return "??" end
    local t = table.create(n)
    for k = 0, n - 1 do t[k + 1] = string.format("%%02x", buffer.readu8(b, k)) end
    return table.concat(t)
end
local queue: { string } = {}
local function say(s: string) table.insert(queue, s) end
for _, t in TABLES do
    for _, way in { "pointer", "inline" } do
        local owner = if way == "pointer" then ptr(BASE + t.rva) else BASE + t.rva
        local data = if owner and owner ~= 0 then ptr(owner + t.off) else nil
        local cb = if owner and owner ~= 0 then vise.memory.read(owner + t.off + 8, 4) else nil
        local count = if cb then buffer.readu16(cb, 0) else 0
        local first = if data and data ~= 0 and count > 0 then key(data, t.stride, 0) else nil
        local last = if first then key(data :: number, t.stride, count - 1) else nil
        say(string.format("%%s (%%s): count %%d first %%s last %%s", t.name, way, count,
            if first then string.format("0x%%08X", first) else "?", if last then string.format("0x%%08X", last) else "?"))
        if first and last and first < last and data then
            for _, h in HASHES do
                local lo, hi = 0, count - 1
                while lo <= hi do
                    local mid = (lo + hi) // 2
                    local k = key(data, t.stride, mid)
                    if not k then break end
                    if k == h then
                        say(string.format("FOUND 0x%%08X in %%s at %%d: %%s", h, t.name, mid, hex(data + mid * t.stride, t.stride)))
                        break
                    elseif k < h then lo = mid + 1 else hi = mid - 1 end
                end
            end
        end
    end
end
say("END")
local i = 1
vise.on_tick(function(_dt: number)
    for _ = 1, 10 do
        local s = queue[i]
        if not s then return end
        vise.log("[reel-item] " .. s)
        i += 1
    end
end)''' % (base, hashes))
