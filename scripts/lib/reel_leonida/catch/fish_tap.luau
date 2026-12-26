-- reel_leonida/catch/fish_tap: listens to the fish-tap plugin (required: the mod stays off without it).
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- The plugin (plugins/fish-tap) reads the game's own STATS::_STAT_FISH_CAUGHT call and
-- sends each one here as an event. This module keeps the last few catches so the catch
-- code can look a fish up by its handle and get the exact weight the catch card shows.
--
-- Without the plugin nothing here fails: present() stays false and take() returns nil,
-- and the caller falls back to a weight roll (see catch/weight).
--
-- No game calls in this file.

local M = {}

local EV_STATUS = "reel_leonida.fish_tap.status"
local EV_CATCH = "reel_leonida.fish_tap.catch"
local EV_WEIGHED = "reel_leonida.fish_tap.weighed"
local EV_ARM = "reel_leonida.fish_tap.arm"
local EV_QUERY = "reel_leonida.fish_tap.query"

local LEASE_MS = 3000       -- how long one "arm" request lasts in the plugin
local ARM_EVERY = 1.0       -- seconds between renewals while weights are wanted
local QUERY_EVERY = 10.0    -- seconds between "are you there?" checks
local PRESENT_FOR = 25.0    -- a status older than this means the plugin went away
local KEEP_CATCH_FOR = 60.0 -- seconds a catch stays available to take()
local KEEP_CATCHES = 8

export type Catch = {
    handle: string?,      -- the fish, as a VISE handle (nil if the event was malformed)
    weight_lb: number?,   -- exactly what the game recorded
    size_class: string,   -- size-class hash as "0x%08X" text
    shape_ok: boolean,    -- false when the call did not have the four cells we expect
    at: number,           -- our clock (seconds) when it arrived
    raw: any,             -- the whole event, for logging
}

local clock = 0.0
local started = false
local status: any = nil
local status_at = -math.huge
local arm_wait, query_wait = 0.0, 0.0
local was_wanted = false
local catches: { Catch } = {}
local listeners: { (kind: string, data: any) -> () } = {}

-- "0x0123456789ABCDEF" -> the 8 bytes of that number, lowest byte first.
local function cell_bytes(hex: any, out: buffer, offset: number): boolean
    if type(hex) ~= "string" or #hex ~= 18 then return false end
    local hi, lo = tonumber(string.sub(hex, 3, 10), 16), tonumber(string.sub(hex, 11, 18), 16)
    if not hi or not lo then return false end
    buffer.writeu32(out, offset, lo)
    buffer.writeu32(out, offset + 4, hi)
    return true
end

-- VISE hands entity handles to Luau as 16 bytes: the lo cell, then the hi cell.
local function to_handle(lo_hex: any, hi_hex: any): string?
    local bytes = buffer.create(16)
    if not cell_bytes(lo_hex, bytes, 0) or not cell_bytes(hi_hex, bytes, 8) then return nil end
    local handle = buffer.tostring(bytes)
    return if vise.native.handle_valid(handle) then handle else nil
end

local function tell(kind: string, data: any)
    for _, fn in listeners do
        local ok, err = pcall(fn, kind, data)
        if not ok then vise.log("[reel] fish_tap listener error: " .. tostring(err)) end
    end
end

local function on_status(payload: any)
    if type(payload) ~= "table" then return end
    local changed = status == nil or status.state ~= payload.state or status.reason ~= payload.reason
    status, status_at = payload, clock
    if changed then tell("status", payload) end
end

local function on_catch(payload: any)
    if type(payload) ~= "table" then return end
    local weight = payload.weight_lb
    local entry: Catch = {
        handle = to_handle(payload.handle_lo, payload.handle_hi),
        weight_lb = if type(weight) == "number" and weight > 0 and weight < 5000 then weight else nil,
        size_class = tostring(payload.size_class),
        shape_ok = payload.shape_ok == true,
        at = clock,
        raw = payload,
    }
    table.insert(catches, entry)
    while #catches > KEEP_CATCHES do table.remove(catches, 1) end
    tell("catch", entry)
end

-- Subscribe to the plugin's events. Safe to call more than once.
function M.start()
    if started then return end
    started = true
    vise.events.on(EV_STATUS, on_status)
    vise.events.on(EV_CATCH, on_catch)
    vise.events.on(EV_WEIGHED, function(payload) tell("weighed", payload) end)
end

-- Call every tick. `wanted` is true while exact weights are worth having (a rod is out).
-- The plugin only runs VISE's tracer while it keeps being asked, so it costs nothing
-- when you are not fishing, and it stops by itself if this script stops.
function M.update(dt: number, wanted: boolean)
    clock += dt
    query_wait -= dt
    if query_wait <= 0 then
        query_wait = QUERY_EVERY
        vise.events.emit(EV_QUERY)
    end
    if wanted then
        arm_wait -= dt
        if arm_wait <= 0 then
            arm_wait = ARM_EVERY
            vise.events.emit(EV_ARM, LEASE_MS)
        end
    elseif was_wanted then
        arm_wait = 0
        vise.events.emit(EV_ARM, 0)
    end
    was_wanted = wanted
end

-- The plugin is loaded and answering.
function M.present(): boolean
    return status ~= nil and clock - status_at <= PRESENT_FOR
end

-- The plugin is reading catches right now.
function M.active(): boolean
    return M.present() and status.state == "armed"
end

-- "armed", "idle", "busy", "yielded", "unavailable", or "absent", plus the plugin's reason.
function M.state(): (string, string)
    if not M.present() then return "absent", "no_plugin" end
    return tostring(status.state), tostring(status.reason)
end

-- The game's record for this fish, if the plugin saw it in the last minute. Removes it.
function M.take(handle: string): Catch?
    for i = #catches, 1, -1 do
        local c = catches[i]
        if clock - c.at > KEEP_CATCH_FOR then
            table.remove(catches, i)
        elseif c.handle == handle then
            table.remove(catches, i)
            return c
        end
    end
    return nil
end

-- kind is "status", "catch" or "weighed". For logging and tests.
function M.listen(fn: (kind: string, data: any) -> ())
    table.insert(listeners, fn)
end

return M
