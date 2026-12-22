-- reel_leonida_label_peek.luau: RESEARCH TOOL, not part of the mod. Read-only.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- Checks the text table layout fish-carry's `text` event relies on (see main.cpp): the pool
-- of loaded text blocks at image+0x0AB44380, each block's hash table, and the text object
-- behind a carcass item's name label. Logs which block holds the label 0x194E64E7, its group,
-- the object and its words. Changes nothing. IMAGE = base in the "matched target image" line.
local IMAGE = 0x7FFFF4F80000
-- The labels the trunk STORAGE list builds a row from (recorded 2026-12-21): the row format
-- for an animal with a discoverable name, the format for one without, and the two other
-- grade names of the iguana carcass.
local WANT = { 0x99738670, 0xB5AC3907, 0x8AA2C0DA, 0x6304C051, 0xF23E866D, 0xE76309FB, 0x81A7F37E, 0x4CF15671 }
local at = 0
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
local function say(s: string) table.insert(queue, "[reel-label] " .. s) end
local done = false
vise.on_tick(function(_dt: number)
    for _ = 1, 10 do
        if sent >= #queue then break end
        sent += 1
        vise.log(queue[sent])
    end
    if done then return end
    at += 1
    local LIKE = WANT[at]
    if not LIKE then done = true return end
    say(string.format("label %08X", LIKE))
    local pool = vise.memory.read(IMAGE + 0x0AB44380, 0x70)
    if not pool then say("pool unreadable") return end
    local elements, size, count, bits = ptr(pool, 0x38), buffer.readu32(pool, 0x40), buffer.readu32(pool, 0x44), ptr(pool, 0x60)
    say(string.format("pool: elements %X, size %d, count %d, bits %X", elements, size, count, bits))
    if elements < 0x10000 or bits < 0x10000 or count == 0 or count > 4096 then return end
    local used = vise.memory.read(bits, (count + 7) // 8)
    if not used then say("bits unreadable") return end
    local tables = 0
    for i = 0, count - 1 do
        if bit32.band(bit32.rshift(buffer.readu8(used, i // 8), i % 8), 1) == 1 then
            local e = vise.memory.read(elements + i * size, 8)
            local p = if e then ptr(e, 0) else 0
            local pp = if p > 0x10000 then vise.memory.read(p, 8) else nil
            local header = if pp then ptr(pp, 0) else 0
            local h = if header > 0x10000 then vise.memory.read(header, 0x20) else nil
            if h then
                local n, groups = buffer.readu32(h, 0), ptr(h, 8)
                if n > 0 and bit32.band(n, n - 1) == 0 and groups > 0x10000 then
                    tables += 1
                    local g = bit32.band(bit32.rshift(LIKE, 7), n - 1)
                    for step = 0, 3 do
                        local grp = vise.memory.read(groups + g * 0x110, 0x110)
                        if not grp then break end
                        local free = false
                        for s = 0, 15 do
                            local c = buffer.readu8(grp, s)
                            if c >= 0x80 then free = true end
                            if c == bit32.band(LIKE, 0x7F) and buffer.readu32(grp, 16 + s * 16) == LIKE then
                                local obj = ptr(grp, 16 + s * 16 + 8)
                                local o = vise.memory.read(obj, 0x20)
                                local w = if o then vise.memory.read(ptr(o, 8), 160) else nil
                                say(string.format("block %d, %d groups", i, n))
                                say(string.format("object %X: %s words: %s", obj, if o then hex(o, 0, 0x20) else "??", if w then (string.gsub(buffer.tostring(w), "%z.*", "")) .. " | " .. hex(w, 0, 48) else "??"))
                            end
                        end
                        if free then break end
                        g = bit32.band(g + 1, n - 1)
                    end
                end
            end
        end
    end
    say(string.format("%d tables looked through", tables))
end)
vise.log("[reel-label] loaded")
