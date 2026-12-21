#!/usr/bin/env python3
"""Writes reel_leonida_model_items.luau: a read-only research script. It reads the game's
model -> items catalogue the way ITEMDATABASE::_GET_MODEL_ITEMS does (impl at image+0x04AAF920,
GTA VI 1.0.2.1): index at *(image+0x0A922F30) { u32 count @+0x14, u32* offsets @+0x18 }, entries
at *(image+0x0AB83EC0) + offset, sorted by the u64 model key at entry+0x20; entry+0x19 == 1,
u32 item count @+0x34, item pointers @+0x38, item hash = u32 @ item+0x20. Changes nothing.
usage: mkmodelitems.py <image base hex> <model key hex> [...]"""
import sys
base = int(sys.argv[1], 16)
keys = ", ".join('{ lo = 0x%08X, hi = 0x%08X }' % (int(k, 16) & 0xFFFFFFFF, int(k, 16) >> 32) for k in sys.argv[2:])
print('''-- reel_leonida_model_items.luau: RESEARCH TOOL, not part of the mod. Read-only.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
local BASE = 0x%X
local KEYS = { %s }
local function ptr(at: number): number?
    local b = vise.memory.read(at, 8)
    if not b then return nil end
    return buffer.readu32(b, 0) + buffer.readu32(b, 4) * 4294967296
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
local index, heap = ptr(BASE + 0x0A922F30), ptr(BASE + 0x0AB83EC0)
if index and heap and index ~= 0 then
    local head = vise.memory.read(index, 0x28)
    local count = if head then buffer.readu32(head, 0x14) else 0
    local offsets = ptr(index + 0x18) or 0
    say(string.format("index %%X heap %%X count %%d sorted %%d dirty %%d head %%s", index, heap, count,
        if head then buffer.readu8(head, 0x20) else -1, if head then buffer.readu8(head, 0x21) else -1, hex(index, 0x28)))
    local function entry(i: number): number?
        local b = vise.memory.read(offsets + i * 4, 4)
        local o = if b then buffer.readu32(b, 0) else 0
        return if o ~= 0 then heap + o else nil
    end
    for _, k in KEYS do
        local lo, hi, found = 0, count - 1, nil
        while lo <= hi do
            local mid = (lo + hi) // 2
            local e = entry(mid)
            local kb = if e then vise.memory.read(e + 0x20, 8) else nil
            if not kb then break end
            local klo, khi = buffer.readu32(kb, 0), buffer.readu32(kb, 4)
            if klo == k.lo and khi == k.hi then
                found = e
                break
            elseif khi < k.hi or (khi == k.hi and klo < k.lo) then lo = mid + 1 else hi = mid - 1 end
        end
        local tag = string.format("model %%08X%%08X", k.hi, k.lo)
        if not found then
            say(tag .. ": no entry")
        else
            say(string.format("%%s: entry %%X: %%s", tag, found, hex(found, 0x80)))
            local eb = vise.memory.read(found, 0x40)
            local n = if eb then buffer.readu32(eb, 0x34) else 0
            local items = ptr(found + 0x38) or 0
            say(string.format("%%s: valid %%d items %%d", tag, if eb then buffer.readu8(eb, 0x19) else -1, n))
            for i = 0, math.min(n, 24) - 1 do
                local it = ptr(items + i * 8)
                if it and it ~= 0 then say(string.format("%%s item %%d at %%X: %%s", tag, i, it, hex(it, 0x60))) end
            end
        end
    end
else
    say("no index")
end
say("END")
local i = 1
vise.on_tick(function(_dt: number)
    for _ = 1, 6 do
        local s = queue[i]
        if not s then return end
        vise.log("[reel-model] " .. s)
        i += 1
    end
end)''' % (base, keys))
