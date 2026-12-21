-- reel_leonida_award_peek.luau: RESEARCH TOOL, not part of the mod. Read-only.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- Reads the game's awards table (manager pointer at image+0x0ABB81F8, game build 1.0.2.1:
-- rows of 0x70 sorted by a u32 key, row pointer at manager+0x18, u16 count at +0x20; a row's
-- item list pointer is at row+0x60 with a u16 count at row+0x68) and logs the award the trunk
-- STOW script used for an iguana (0xE60B22ED) plus every award whose item list holds one of
-- the iguana's nine carcass items. Purpose: learn how the script gets from a carcass item to
-- its award. Changes nothing. IMAGE is the base in the "matched target image" line of vise.log.
local IMAGE = 0x7FF825DD0000
local AWARD = 0xE60B22ED
local ITEMS = { 0x08F159F4, 0x0BF1E8BC, 0x194E64E7, 0x4B0FC783, 0x4CF15671, 0x586A4968, 0x6392773C, 0x81A7F37E, 0xFDDE42DF }
local PER_TICK = 40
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
local function say(s: string) table.insert(queue, "[reel-award] " .. s) end
local want: { [number]: boolean } = {}
for _, h in ITEMS do want[h] = true end

local rows, count, at = 0, 0, 0
local state = "start"
local hits = 0
local function row_out(i: number, row: buffer, why: string)
    local list, n = ptr(row, 0x60), buffer.readu16(row, 0x68)
    say(string.format("award %08X row %d (%s): %s", buffer.readu32(row, 0), i, why, hex(row, 0, 0x70)))
    local l = if n > 0 then vise.memory.read(list, math.min(n, 8) * 0x10) else nil
    if l then say(string.format("award %08X   list of %d: %s", buffer.readu32(row, 0), n, hex(l, 0, buffer.len(l)))) end
end
vise.on_tick(function(_dt: number)
    for _ = 1, 10 do
        if sent >= #queue then break end
        sent += 1
        vise.log(queue[sent])
    end
    if state == "start" then
        state = "scan"
        local p = vise.memory.read(IMAGE + 0x0ABB81F8, 8)
        local head = if p then vise.memory.read(ptr(p, 0), 0x28) else nil
        if not head then say("awards manager unreadable") state = "done" return end
        rows, count = ptr(head, 0x18), buffer.readu16(head, 0x20)
        say(string.format("awards: %d rows at %X; head %s", count, rows, hex(head, 0, 0x28)))
    elseif state == "scan" then
        for _ = 1, PER_TICK do
            if at >= count then
                state = "done"
                say(string.format("END: %d awards looked at, %d shown", count, hits))
                return
            end
            local row = vise.memory.read(rows + at * 0x70, 0x70)
            if row then
                local key = buffer.readu32(row, 0)
                local why: string? = if key == AWARD then "the stow award" else nil
                local list, n = ptr(row, 0x60), buffer.readu16(row, 0x68)
                if not why and n > 0 and n <= 8 then
                    local l = vise.memory.read(list, n * 0x10)
                    if l then
                        for o = 0, n * 0x10 - 4, 4 do
                            if want[buffer.readu32(l, o)] then why = string.format("holds %08X", buffer.readu32(l, o)) break end
                        end
                    end
                end
                if why and hits < 30 then hits += 1 row_out(at, row, why) end
            end
            at += 1
        end
    end
end)
