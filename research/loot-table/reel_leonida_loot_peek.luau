-- reel_leonida_loot_peek.luau: RESEARCH TOOL, not part of the mod. Read-only.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- Reads the game's loot manager (pointer at image+0x099A9F98, game build 1.0.2.1) and logs
-- the loot table a model's loot key leads to. A carried animal's model record holds that key
-- at +0x68; the trunk STOW script asks the manager for it and gets the award that becomes the
-- animal's carcass item. Layout read from the exe (0x140B49020, 0x14300E330, 0x140B48A70):
--   manager: +0x00 pointer to extra maps (0x18 each), +0x08 u16 count, +0x10 the base map
--   map:     +0x08 u32 group count (power of two), +0x10 pointer to groups
--   group:   16 control bytes (key & 0x7F, top bit set = empty), then 16 slots of 0x28
--   slot:    +0x00 u32 key, +0x10 pointer to rows, +0x18 u16 row count, +0x20 mode, +0x24 flags
--   row:     0x28 bytes: +0x00 u32 key, +0x08 u64, +0x10 u32 condition, +0x14 f32 weight,
--            +0x18 u32 kind, +0x1C u32 least, +0x20 u32 most
-- Changes nothing. IMAGE is the base in the "matched target image" line of vise.log.
local IMAGE = 0x7FF825DD0000
local KEYS = {
    { "iguana", 0xB02DE3CC },
    { "fish 7F9C9A53448B095E", 0xED612CDC },
    { "fish 763AEC56FEF02612", 0x71F9E2BB },
    { "fish 394D5729078711DB", 0x6F9A0E98 },
}
local function hex(b: buffer, from: number, n: number): string
    local t = table.create(n)
    for k = 0, n - 1 do t[k + 1] = string.format("%02x", buffer.readu8(b, from + k)) end
    return table.concat(t)
end
local function ptr(b: buffer, off: number): number
    return buffer.readu32(b, off) + buffer.readu32(b, off + 4) * 4294967296
end
-- vise.log keeps 16 lines a tick: lines wait in a queue and go out 10 a tick
local queue: { string } = {}
local function say(s: string) table.insert(queue, "[reel-loot] " .. s) end

local function find(map: number, key: number): (number?, string?)
    local head = vise.memory.read(map, 0x18)
    if not head then return nil, "map unreadable" end
    local groups_n, groups = buffer.readu32(head, 8), ptr(head, 0x10)
    if groups_n == 0 then return nil, "empty map" end
    local want = bit32.band(key, 0x7F)
    local g = bit32.band(bit32.rshift(key, 7), groups_n - 1)
    for _ = 1, groups_n do
        local grp = vise.memory.read(groups + g * 0x290, 0x290)
        if not grp then return nil, "group unreadable" end
        local empty = false
        for i = 0, 15 do
            local c = buffer.readu8(grp, i)
            if c == want and buffer.readu32(grp, 0x10 + i * 0x28) == key then
                return groups + g * 0x290 + 0x10 + i * 0x28, nil
            end
            if c >= 0x80 then empty = true end
        end
        if empty then return nil, nil end
        g = bit32.band(g + 1, groups_n - 1)
    end
    return nil, nil
end

local maps: { number } = {}
local function show(name: string, key: number, depth: number)
    local hit = false
    for mi, map in maps do
        local slot, err = find(map, key)
        if err then say(string.format("%s key %08X map %d: %s", name, key, mi, err)) end
        if slot then
            hit = true
            local s = vise.memory.read(slot, 0x28)
            if s then
                local rows, n = ptr(s, 0x10), buffer.readu16(s, 0x18)
                say(string.format("%s key %08X map %d slot %X: %s", name, key, mi, slot, hex(s, 0, 0x28)))
                for r = 0, math.min(n, 24) - 1 do
                    local row = vise.memory.read(rows + r * 0x28, 0x28)
                    if row then
                        say(string.format("%s   row %d: %s", name, r, hex(row, 0, 0x28)))
                        if depth < 3 then show(name .. " > " .. string.format("%08X", buffer.readu32(row, 0)), buffer.readu32(row, 0), depth + 1) end
                    end
                end
            end
        end
    end
    if not hit and depth == 0 then say(string.format("%s key %08X: in NO map", name, key)) end
end

local done = false
local sent = 0
vise.on_tick(function(_dt: number)
    if done then
        for _ = 1, 10 do
            if sent >= #queue then return end
            sent += 1
            vise.log(queue[sent])
        end
        return
    end
    done = true
    local p = vise.memory.read(IMAGE + 0x099A9F98, 8)
    if not p then say("manager pointer unreadable") return end
    local mgr = ptr(p, 0)
    local head = vise.memory.read(mgr, 0x40)
    if not head then say("manager unreadable") return end
    say(string.format("manager %X: %s", mgr, hex(head, 0, 0x40)))
    table.insert(maps, mgr + 0x10)
    local extra, n = ptr(head, 0), buffer.readu16(head, 8)
    for i = 0, math.min(n, 16) - 1 do table.insert(maps, extra + i * 0x18) end
    for mi, map in maps do
        local h = vise.memory.read(map, 0x18)
        say(string.format("map %d at %X: %s", mi, map, if h then hex(h, 0, 0x18) else "??"))
    end
    for _, k in KEYS do show(k[1], k[2], 0) end
    say("END")
end)
