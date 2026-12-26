-- reel_leonida_ped_scan.luau: RESEARCH TOOL, not part of the mod. Read-only.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- Looks through the game's data heap (where the item catalogs live, 0x20_0000_0000 up) for
-- the model keys of a huntable animal and of a fish, and for the "huntable" value the
-- animal's ped entry has in metapeds (0x087D1FC0). Logs where each is seen and the bytes
-- around the keys, so the loaded shape of a ped entry can be compared. Changes nothing.
local FROM, TO = 0x2000000000, 0x2040000000
local PAGE = 4096
local PER_TICK = 250
local KEYS = {
    { name = "iguana", lo = 0x3DC3D199, hi = 0xF5AFAB9D },
    { name = "FISH", lo = 0x7F81E808, hi = 0x8B19306E },
}
local function le(...: number): string
    local t = {}
    for _, v in { ... } do
        for k = 0, 3 do table.insert(t, string.char(bit32.extract(v, k * 8, 8))) end
    end
    return table.concat(t)
end
local NEEDLES = {
    { name = "iguana", bytes = le(KEYS[1].lo, KEYS[1].hi), align = 8, show = 14 },
    { name = "FISH", bytes = le(KEYS[2].lo, KEYS[2].hi), align = 8, show = 14 },
    { name = "value", bytes = le(0x087D1FC0), align = 4, show = 40 },
}
local at = FROM
local seen = { iguana = 0, FISH = 0, value = 0 }
local readable = 0
local done = false
local function hex(b: buffer, from: number, n: number): string
    local t = table.create(n)
    for k = 0, n - 1 do t[k + 1] = string.format("%02x", buffer.readu8(b, from + k)) end
    return table.concat(t)
end
vise.on_tick(function(_dt: number)
    if done then return end
    for _ = 1, PER_TICK do
        if at >= TO then
            done = true
            vise.log(string.format("[reel-scan] END: %d MB readable, iguana %d, fish %d, value %d",
                readable * PAGE // 1048576, seen.iguana, seen.FISH, seen.value))
            return
        end
        local b = vise.memory.read(at, PAGE)
        if b then
            readable += 1
            -- one find a pattern a page: a callback may only run 120000 steps
            local text = buffer.tostring(b)
            for _, n in NEEDLES do
                local from = 1
                while true do
                    local f = string.find(text, n.bytes, from, true)
                    if not f then break end
                    from = f + 1
                    if (f - 1) % n.align == 0 then
                        seen[n.name] += 1
                        if seen[n.name] <= n.show then
                            local w = vise.memory.read(at + f - 1 - 64, 256)
                            vise.log(string.format("[reel-scan] %s at %X: %s", n.name, at + f - 1, if w then hex(w, 0, 256) else "??"))
                        end
                    end
                end
            end
        end
        at += PAGE
    end
end)
