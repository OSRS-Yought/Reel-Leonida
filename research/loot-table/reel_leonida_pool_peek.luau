-- reel_leonida_pool_peek.luau: RESEARCH TOOL, not part of the mod. Read-only.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- Follow-up to reel_leonida_award_peek: the carcass award 0xE60B22ED lists 204 award POOLS
-- (u32 keys at row+0x60) and 204 entries of 0x30 sorted by item hash (row+0x20). This logs
-- the pool rows (0x48 each, manager+0x30, u16 count at +0x38) that hold the iguana's carcass
-- items, their 12-byte elements, the award's entries for those items and what the pointer at
-- entry+0x28 leads to. Changes nothing. IMAGE = base in the "matched target image" log line.
local IMAGE = 0x7FF825DD0000
local AWARD = 0xE60B22ED
local ITEMS = { 0x08F159F4, 0x0BF1E8BC, 0x194E64E7, 0x4B0FC783, 0x4CF15671, 0x586A4968, 0x6392773C, 0x81A7F37E, 0xFDDE42DF }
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
local function say(s: string) table.insert(queue, "[reel-pool] " .. s) end
local function raw(name: string, at: number, n: number)
    local b = if at > 0x10000 then vise.memory.read(at, n) else nil
    say(string.format("%s %X: %s", name, at, if b then hex(b, 0, n) else "??"))
end
local want: { [number]: boolean } = {}
for _, h in ITEMS do want[h] = true end
local state, at = "start", 0
local mgr, prows, pn, arow = 0, 0, 0, nil :: buffer?
vise.on_tick(function(_dt: number)
    for _ = 1, 10 do
        if sent >= #queue then break end
        sent += 1
        vise.log(queue[sent])
    end
    if state == "start" then
        state = "pools"
        local p = vise.memory.read(IMAGE + 0x0ABB81F8, 8)
        mgr = if p then ptr(p, 0) else 0
        local head = vise.memory.read(mgr, 0x80)
        if not head then say("manager unreadable") state = "done" return end
        say(string.format("manager %X: %s", mgr, hex(head, 0, 0x80)))
        prows, pn = ptr(head, 0x30), buffer.readu16(head, 0x38)
        -- the award's row, by halving
        local rows, n = ptr(head, 0x18), buffer.readu16(head, 0x20)
        local lo, hi = 0, n - 1
        while lo <= hi do
            local mid = (lo + hi) // 2
            local r = vise.memory.read(rows + mid * 0x70, 0x70)
            if not r then break end
            local k = buffer.readu32(r, 0)
            if k == AWARD then arow = r break elseif k < AWARD then lo = mid + 1 else hi = mid - 1 end
        end
    elseif state == "pools" then
        for _ = 1, 60 do
            if at >= pn then state = "award" return end
            local row = vise.memory.read(prows + at * 0x48, 0x48)
            if row then
                local list, n = ptr(row, 0x18), buffer.readu16(row, 0x20)
                local el = if n > 0 and list > 0x10000 then vise.memory.read(list, 12) else nil
                if el and want[buffer.readu32(el, 0)] then
                    say(string.format("pool row %d for item %08X: %s", at, buffer.readu32(el, 0), hex(row, 0, 0x48)))
                    raw("  elements", list, math.min(n, 4) * 12)
                end
            end
            at += 1
        end
    elseif state == "award" then
        state = "done"
        if not arow then say("award row not found") return end
        local entries, n = ptr(arow, 0x20), buffer.readu16(arow, 0x28)
        local pools = ptr(arow, 0x60)
        local shown = 0
        for i = 0, n - 1 do
            local e = vise.memory.read(entries + i * 0x30, 0x30)
            if e and (want[buffer.readu32(e, 0)] or i < 2) and shown < 12 then
                shown += 1
                say(string.format("award entry %d: %s", i, hex(e, 0, 0x30)))
                raw("  entry+0x28 leads to", ptr(e, 0x28) - 0x10, 0x30)
                local pk = vise.memory.read(pools + i * 4, 4)
                say(string.format("  pool key at the same index: %08X", if pk then buffer.readu32(pk, 0) else 0))
            end
        end
        raw("award +0x30 list", ptr(arow, 0x30), 0x20)
        say("END")
    end
end)
