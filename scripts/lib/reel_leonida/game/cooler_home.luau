-- reel_leonida/game/cooler_home: after a restart of the game the cooler is in the player's own vehicle.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- The game does not load a save back to the exact place it was made: the player and their
-- vehicle are set down somewhere near by, and every vehicle handle of the last run names
-- nothing. A cooler left "where it was" would mean a walk back for it after every launch
-- and every crash. So the rule is the game's own rule for long guns, which are in the trunk
-- after a load wherever they were: after a restart the cooler is in the vehicle the player
-- owns and has out, wherever it stood when the game was left.
--
-- Not known yet, and logged: whether the "mission entity and not stolen" mark (tested on a
-- Sandking XT, a Squalo and a stolen Gresley, outside missions) also holds for a vehicle the
-- game has just set down after a load.

local M = {}

local EV_ASK, EV_IS = "reel_leonida.fish_carry.session", "reel_leonida.fish_carry.session_is"

local now: string? = nil       -- this run of the game, as the fish-carry plugin names it
local listening = false
local ask_wait = 0.0
local asked_for = 0.0

local function valid(h: any): boolean
    return type(h) == "string" and vise.native.handle_valid(h)
end

local function read(name: string, shape: string, ...: any): any
    local ok, v = pcall(vise.native.call, name, shape, ...)
    return if ok then v else nil
end

-- Whether a save written in run `saved` is being read in another run of the game.
-- nil = this run is not known (yet). A save with no run in it was written by an older build
-- or without the plugin: it counts as another run only once this run is known.
function M.restarted(saved: string?, this: string?): boolean?
    if this == nil then return nil end
    return saved ~= this
end

-- This run of the game (nil until the plugin has answered). Call every tick with dt; it
-- asks the plugin about once a second until it answers. `M.waited()` says for how long.
function M.session(dt: number): string?
    if now then return now end
    if not listening then
        listening = true
        vise.events.on(EV_IS, function(payload: any)
            if type(payload) == "table" and type(payload.started) == "string" and string.match(payload.started, "^%d+$") then
                now = payload.started
            end
        end)
    end
    asked_for += dt
    ask_wait -= dt
    if ask_wait <= 0 then
        ask_wait = 1.0
        pcall(vise.events.emit, EV_ASK)
    end
    return nil
end

function M.waited(): number
    return asked_for
end

-- Whether this vehicle is the player's own: kept by the game and not stolen. Only means
-- something outside a mission (a mission's vehicles are kept by the game too).
-- A vehicle somebody else drives is not the player's either: a hired ride is kept by the game
-- and not stolen, and the cooler went into the back of one (in game, 2026-12-23).
function M.owned(veh: any, ped: string?): boolean
    if not valid(veh) then return false end
    if read("ENTITY::DOES_ENTITY_EXIST", "h->b", veh) ~= true then return false end
    if read("ENTITY::IS_ENTITY_A_VEHICLE", "h->b", veh) ~= true then return false end
    if M.driven_by_other(veh, ped) then return false end
    return read("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", veh) == true
        and read("VEHICLE::IS_VEHICLE_STOLEN", "h->b", veh) == false
end

-- Whether somebody other than the player sits at the wheel (seat -1 is the driver's).
function M.driven_by_other(veh: any, ped: string?): boolean
    local driver = read("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", veh, -1)
    return valid(driver) and driver ~= ped and read("ENTITY::DOES_ENTITY_EXIST", "h->b", driver) == true
end

-- The vehicles the game lists around the player (about 50 to 60 m, 32 at most). The game
-- answers with the address of a list it has just made: 16-byte handles from +0x28, read in
-- the same tick. Slots that hold no handle are skipped.
local function near_by(ped: string): { string }
    local out = buffer.create(64)
    if not pcall(vise.native.call, "PED::GET_PED_NEARBY_VEHICLES", "h,buf->", ped, out) then return {} end
    local at = buffer.readu32(out, 0) + buffer.readu32(out, 4) * 4294967296
    if at < 0x10000 then return {} end
    local ok, list = pcall(vise.memory.read, at + 0x28, 32 * 16)
    if not ok or type(list) ~= "buffer" or buffer.len(list) < 32 * 16 then return {} end
    local found: { string } = {}
    for i = 0, 31 do
        local h = buffer.readstring(list, i * 16, 16)
        if valid(h) then table.insert(found, h) end
    end
    return found
end

-- The player's own vehicles that are out, nearest first; and what each read answered, for the
-- log. On a fresh load the three direct reads answered nothing with the truck beside the
-- player (in game, 2026-12-21), so the vehicles around the player are gone through as well.
-- Never the closest-vehicle call (it faults inside the game on a fresh launch).
function M.find(ped: string): ({ string }, string)
    local said: { string } = {}
    local found: { string } = {}
    local function take(veh: any): string
        if not valid(veh) or read("ENTITY::DOES_ENTITY_EXIST", "h->b", veh) ~= true then return "none" end
        if M.driven_by_other(veh, ped) then return "somebody else drives it" end
        if not M.owned(veh, ped) then return "not the player's" end
        if not table.find(found, veh) then table.insert(found, veh) end
        return "owned"
    end
    local reads = {
        { "seated in", "PED::GET_VEHICLE_PED_IS_USING", "h,b->h", { ped, false } },
        { "player's last", "PLAYER::GET_PLAYERS_LAST_VEHICLE", "->h", {} },
        { "character's", "PERSCHAR::_GET_PERSCHAR_VEHICLE", "h->h", { ped } },
    }
    for _, r in reads do
        table.insert(said, r[1] .. ": " .. take(read(r[2], r[3], table.unpack(r[4]))))
    end
    local around = near_by(ped)
    local own = 0
    for _, veh in around do
        if take(veh) == "owned" then own += 1 end
    end
    table.insert(said, string.format("near by: %d, %d owned", #around, own))
    local function place(e: string): (number?, number?, number?)
        local ok, x, y, z = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", e, true)
        if not ok or type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" then return nil, nil, nil end
        return x, y, z
    end
    local px, py, pz = place(ped)
    if px and py and pz and #found > 1 then
        local far: { [string]: number } = {}
        for _, veh in found do
            local x, y, z = place(veh)
            far[veh] = if x and y and z then (x - px) ^ 2 + (y - py) ^ 2 + (z - pz) ^ 2 else math.huge
        end
        table.sort(found, function(a: string, b: string) return far[a] < far[b] end)
    end
    return found, table.concat(said, ", ")
end

return M
