-- reel_leonida_lootflag_peek.luau: RESEARCH TOOL, not part of the mod. Read-only.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- The loot row test (exe 0x140B48D50) asks, for a row that names an item (kind 0x0B),
-- fn 0x1406132B0(*(image+0x0A922F90), item, 0x10): an open-addressed table of 16-byte
-- entries {u32 key, u64 pointer to a flags byte} (capacity u32 at +0, count i32 at +4,
-- entries pointer at +8, linear probing, key 0 = free). The row only passes when the
-- flags byte has bit 0x10. This logs that table's header and what it holds for an
-- iguana carcass item, the generic items and two of the mod's fish items. Changes nothing.
-- IMAGE = base in the "matched target image" log line.
local IMAGE = 0x7FF825DD0000
local ITEMS = { 0x194E64E7, 0x08F159F4, 0x36570765, 0x49D27B05, 0xF317EE81, 0x2124F5E9 }
local function hex(b: buffer, from: number, n: number): string
    local t = table.create(n)
    for k = 0, n - 1 do t[k + 1] = string.format("%02x", buffer.readu8(b, from + k)) end
    return table.concat(t)
end
local function ptr(b: buffer, off: number): number
    return buffer.readu32(b, off) + buffer.readu32(b, off + 4) * 4294967296
end
local queue: { string } = {}
local sent = 0
local function say(s: string) table.insert(queue, "[reel-flag] " .. s) end
local done = false
vise.on_tick(function(_dt: number)
    for _ = 1, 10 do
        if sent >= #queue then break end
        sent += 1
        vise.log(queue[sent])
    end
    if done then return end
    done = true
    local p = vise.memory.read(IMAGE + 0x0A922F90, 8)
    local obj = if p then ptr(p, 0) else 0
    local head = if obj > 0x10000 then vise.memory.read(obj, 0x40) else nil
    if not head then say("table object unreadable") return end
    say(string.format("object %X: %s", obj, hex(head, 0, 0x40)))
    local cap, count, rows = buffer.readu32(head, 0), buffer.readi32(head, 4), ptr(head, 8)
    say(string.format("capacity %d, count %d, entries at %X", cap, count, rows))
    if cap == 0 or rows < 0x10000 then return end
    for _, item in ITEMS do
        local at, found = bit32.band(item, cap - 1), false
        for step = 0, 63 do
            local e = vise.memory.read(rows + at * 16, 16)
            if not e then say(string.format("item %08X: entry %d unreadable", item, at)) break end
            local key = buffer.readu32(e, 0)
            if key == item then
                local v = ptr(e, 8)
                local f = if v > 0x10000 then vise.memory.read(v, 0x40) else nil
                say(string.format("item %08X: entry %d (+%d steps) %s -> %X: %s", item, at, step, hex(e, 0, 16), v, if f then hex(f, 0, 0x40) else "??"))
                found = true
                break
            elseif key == 0 then
                say(string.format("item %08X: NOT in the table (free entry %d after %d steps)", item, at, step))
                found = true
                break
            end
            at = bit32.band(at + 1, cap - 1)
        end
        if not found then say(string.format("item %08X: no end within 64 steps", item)) end
    end
end)
vise.log("[reel-flag] loaded")
