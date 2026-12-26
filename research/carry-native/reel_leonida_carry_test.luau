-- reel_leonida_carry_test.luau: RESEARCH TEST, not part of the mod.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- Question: does the game's own carry system give a prop the ringed PICK UP prompt?
-- Replays what the Recalibration mission recording showed (research/recalibration-mission):
--   TASK::_REQUEST_CARRIABLE_CONFIG(config, ped), _HAS_REQUESTED_CARRIABLE_CONFIG_LOADED,
--   ENTITY::_SET_ENTITY_CARRYING_FLAG(entity, flag, on), TASK::TASK_CARRIABLE(entity, config, carrier, ?, ?)
-- The last two values of TASK_CARRIABLE were not recorded; they are guesses (RDR2 uses 0 and 512).
--
-- Num 8: put a cooler down in front of you (or remove it).
-- Num 9: remove it, put a new one down and try the next way on it.
-- Num 7: hand the cooler that is down to the player with the same call (carrier = you).
-- Round 1 (2026-12-18): way 1 made the game report the cooler as carriable, but no PICK UP
-- prompt showed. Ways 2 to 4 ran on the cooler that was being removed (fixed here).
-- Log lines start with [reel-carry].

local GameUI = require("game_ui")

local MODEL = "prop_am_con_bag_player_fish_cooler_01a"
local WAYS = {
    { config = 0xF381087C, a = 0, b = 0 },     -- seen with no carrier: "made carriable"
    { config = 0x54715E90, a = 0, b = 0 },     -- requested for the player before the boat
    { config = 0x0D46CA60, a = 0, b = 0 },     -- seen with a carrier
}
local NONE = string.rep("\0", 16)
local AHEAD, FEET = 1.2, 1.0

local function log(s: string) vise.log("[reel-carry] " .. s) end
local function hint(body: string) pcall(GameUI.hint, "REEL LEONIDA TEST", body, 6) end
local function native(name: string, sig: string, ...: any): (boolean, any, any, any)
    local ok, a, b, c = pcall(vise.native.call, name, sig, ...)
    if not ok then log("call FAILED: " .. name .. " (" .. tostring(a) .. ")") end
    return ok, a, b, c
end
local function valid(h: any): boolean
    return type(h) == "string" and vise.native.handle_valid(h)
end

local way = 0
local cooler: string? = nil
local asked_at: { number }? = nil
local asking_for, find_wait = 0.0, 0.0
local pending: any = nil      -- the way waiting for its config to load
local pending_for = 0.0
local watch = 0.0
local last_state = ""

local dead: { [string]: boolean } = {}   -- coolers already removed; the game takes a moment

local function remove_cooler()
    if cooler then
        dead[cooler] = true
        native("ENTITY::DELETE_ENTITY", "buf->", buffer.fromstring(cooler))
        log("cooler removed")
    end
    cooler, asked_at, pending = nil, nil, nil
end

local function place()
    local ok_p, ped = native("PLAYER::PLAYER_PED_ID", "->h")
    if not ok_p or not valid(ped) then return end
    local ok_c, x, y, z = native("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    local ok_f, fx, fy = native("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", ped)
    if not ok_c or type(x) ~= "number" then return end
    if not ok_f or type(fx) ~= "number" then fx, fy = 0, 1 end
    local px, py, pz = x + fx * AHEAD, y + fy * AHEAD, z - FEET
    local ok, queued = native("VISE::_CREATE_OBJECT", "u64,v3,b->i32", vise.mm3_64(MODEL), px, py, pz, true)
    log(string.format("asked for a cooler: ok=%s queued=%s", tostring(ok), tostring(queued)))
    if ok and queued == 1 then asked_at, asking_for, find_wait = { px, py, pz }, 0.0, 0.0 end
end

local function apply(w: any)
    local h = cooler
    if not h then return end
    local ok1 = native("ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,i32,b->", h, 0, true)
    local ok2 = native("TASK::TASK_CARRIABLE", "h,u32,h,i32,i32->", h, w.config, NONE, w.a, w.b)
    log(string.format("way %d applied: config=0x%08X last=%d,%d flag_ok=%s carriable_ok=%s", way, w.config, w.a, w.b,
        tostring(ok1), tostring(ok2)))
    hint(string.format("Way %d of %d is on the cooler. Walk up to it: is there a PICK UP prompt?", way, #WAYS))
end

local function start_way()
    local w = WAYS[way]
    if not w or not cooler then return end
    local ok_p, ped = native("PLAYER::PLAYER_PED_ID", "->h")
    if not ok_p or not valid(ped) then return end
    local ok = native("TASK::_REQUEST_CARRIABLE_CONFIG", "u32,h->", w.config, ped)
    log(string.format("way %d: asked the game to load config 0x%08X: ok=%s", way, w.config, tostring(ok)))
    pending, pending_for = w, 0.0
end

local function look_for(dt: number)
    local at = asked_at
    if not at or cooler then return end
    asking_for += dt
    find_wait -= dt
    if find_wait > 0 then return end
    find_wait = 0.25
    for _, mission in { true, false } do
        local ok, h = pcall(vise.native.call, "OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h",
            at[1], at[2], at[3], 3.0, vise.mm3_64(MODEL), 0, mission)
        if ok and valid(h) and not dead[h] then
            cooler, asked_at = h, nil
            log(string.format("cooler found after %.1fs", asking_for))
            if way >= 1 then start_way() else hint("Plain cooler is down. Press Num 9 to try the first carry way.") end
            return
        end
    end
    if asking_for >= 10 then
        log("cooler NOT found")
        hint("No cooler appeared. See the log.")
        asked_at = nil
    end
end

local function pending_tick(dt: number)
    local w = pending
    if not w then return end
    pending_for += dt
    local ok_p, ped = native("PLAYER::PLAYER_PED_ID", "->h")
    if not ok_p or not valid(ped) then return end
    local ok, loaded = pcall(vise.native.call, "TASK::_HAS_REQUESTED_CARRIABLE_CONFIG_LOADED", "u32,h->b", w.config, ped)
    if (ok and loaded == true) or pending_for >= 3.0 then
        log(string.format("config loaded=%s after %.1fs (call ok=%s)", tostring(loaded), pending_for, tostring(ok)))
        pending = nil
        apply(w)
    end
end

local function hand_over()
    local h, w = cooler, WAYS[math.max(way, 1)]
    if not h then
        hint("No cooler is down. Press Num 9 first.")
        return
    end
    local ok_p, ped = native("PLAYER::PLAYER_PED_ID", "->h")
    if not ok_p or not valid(ped) then return end
    local ok1 = native("ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,i32,b->", h, 0x20000, true)
    local ok2 = native("TASK::TASK_CARRIABLE", "h,u32,h,i32,i32->", h, w.config, ped, 0, 0)
    log(string.format("HAND OVER with config 0x%08X: flag_ok=%s carriable_ok=%s", w.config, tostring(ok1), tostring(ok2)))
    hint("Asked the game to put the cooler in your hands. Did your character pick it up?")
end

-- Says, once a change, what the game thinks of the cooler and of the player's hands.
local function watch_tick(dt: number)
    watch -= dt
    if watch > 0 or not cooler then return end
    watch = 0.5
    local h = cooler
    local _, exists = pcall(vise.native.call, "ENTITY::DOES_ENTITY_EXIST", "h->b", h)
    local _, is_c = pcall(vise.native.call, "TASK::GET_IS_CARRIABLE_ENTITY", "h->b", h)
    local _, ped = pcall(vise.native.call, "PLAYER::PLAYER_PED_ID", "->h")
    local carrying: any = "?"
    if valid(ped) then _, carrying = pcall(vise.native.call, "ENTITY::_GET_IS_CARRYING_SOMETHING", "h->b", ped) end
    local state = string.format("exists=%s carriable=%s player_carrying=%s", tostring(exists), tostring(is_c), tostring(carrying))
    if state ~= last_state then
        last_state = state
        log("state: " .. state)
    end
end

vise.on_tick(function(dt: number)
    pcall(GameUI.update)
    local ok8, n8 = pcall(vise.input.just_pressed, "NUMPAD8")
    local ok9, n9 = pcall(vise.input.just_pressed, "NUMPAD9")
    if ok8 and n8 == true then
        if cooler or asked_at then
            remove_cooler()
            hint("Cooler removed.")
        else
            place()
        end
    elseif select(2, pcall(vise.input.just_pressed, "NUMPAD7")) == true then
        hand_over()
    elseif ok9 and n9 == true then
        remove_cooler()
        way = way % #WAYS + 1
        log("---- way " .. tostring(way) .. " ----")
        place()
    end
    look_for(dt)
    pending_tick(dt)
    watch_tick(dt)
end)

vise.on_unload(function()
    remove_cooler()
end)

log("loaded: Num 8 cooler down/remove, Num 9 next carry way (" .. tostring(#WAYS) .. " ways), Num 7 hand it to me")
