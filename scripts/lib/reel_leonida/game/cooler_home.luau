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
-- FIRST TRY 2026-12-21, unseen in game. Two things are not known yet and are logged:
--   which of the reads below names the player's vehicle right after a load, and
--   whether the "mission entity and not stolen" mark (tested on a Sandking XT, a Squalo and
--   a stolen Gresley, outside missions) also holds for a vehicle the game has just set down.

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
function M.owned(veh: any): boolean
    if not valid(veh) then return false end
    if read("ENTITY::DOES_ENTITY_EXIST", "h->b", veh) ~= true then return false end
    if read("ENTITY::IS_ENTITY_A_VEHICLE", "h->b", veh) ~= true then return false end
    return read("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", veh) == true
        and read("VEHICLE::IS_VEHICLE_STOLEN", "h->b", veh) == false
end

-- The player's own vehicle, or nil; and what each read answered, for the log. Never the
-- closest-vehicle call (it faults inside the game on a fresh launch).
function M.find(ped: string): (string?, string)
    local said: { string } = {}
    local found: string? = nil
    local reads = {
        { "seated in", "PED::GET_VEHICLE_PED_IS_USING", "h,b->h", { ped, false } },
        { "player's last", "PLAYER::GET_PLAYERS_LAST_VEHICLE", "->h", {} },
        { "character's", "PERSCHAR::_GET_PERSCHAR_VEHICLE", "h->h", { ped } },
    }
    for _, r in reads do
        local veh = read(r[2], r[3], table.unpack(r[4]))
        local what = "none"
        if valid(veh) and read("ENTITY::DOES_ENTITY_EXIST", "h->b", veh) == true then
            local own = M.owned(veh)
            what = if own then "owned" else "not the player's"
            if own and not found then found = veh end
        end
        table.insert(said, r[1] .. ": " .. what)
    end
    return found, table.concat(said, ", ")
end

return M
