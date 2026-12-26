-- reel_leonida_fish_hand_test.luau: RESEARCH TEST, not part of the mod.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- Question: can a fish taken out of the cooler sit in the player's hand like a beer does,
-- with the game's own DROP / THROW prompts? Spawns a fish and hands it to the player with
-- the game's carry call (see research/carry-native).
--
-- Num 8: put a fish in my hand (carry style N).
-- Num 9: next carry style (1 one hand at the side, 2 two hands in front, 3 shoulder, 4 body).
-- Num 7: remove the test fish.
-- Num 4: switch "kill the fish first" on or off.
-- Draws nothing on screen. Log lines start with [reel-hand].

local NpcDirector = require("npc_director")

local FISH = "0xC70D3751ADB2F360" -- vise-validate: model-hash; Atlantic Spanish mackerel
local STYLES = { 0x54715E90, 0x0D46CA60, 0xF381087C, 0x37698242 }   -- last one: what the game uses for a body

local function log(s: string) vise.log("[reel-hand] " .. s) end
local function native(name: string, sig: string, ...: any): (boolean, any, any, any)
    local ok, a, b, c = pcall(vise.native.call, name, sig, ...)
    if not ok then log("call FAILED: " .. name .. " (" .. tostring(a) .. ")") end
    return ok, a, b, c
end
local function valid(h: any): boolean
    return type(h) == "string" and vise.native.handle_valid(h)
end
local function player(): string?
    local ok, ped = native("PLAYER::PLAYER_PED_ID", "->h")
    return if ok and valid(ped) then ped else nil
end

local director = NpcDirector.Director.new({ default_cleanup_mode = "delete" })
local style = 1
local fish: string? = nil
local waiting = false
local pending: string? = nil     -- fish waiting for its carry config
local pending_for = 0.0
local watch, last_state = 0.0, ""
local ready: string? = nil       -- fish made carriable, waiting a moment before the hand-over
local ready_for = 0.0
local dying: string? = nil       -- killed fish, waiting for the death to take
local dying_for = 0.0

local function remove_fish()
    local h = fish
    fish, pending, ready, dying = nil, nil, nil, nil
    if h and valid(h) then
        native("ENTITY::DELETE_ENTITY", "buf->", buffer.fromstring(h))
        log("fish removed")
    end
end

local NONE = string.rep("\0", 16)

-- Round 1: the fish was spawned ahead of the player (over the water at a dock edge) and
-- was handed over without first being made carriable; nothing reached the hand.
-- Round 3: no style puts a LIVE fish in the hand, and a real catch is not in the carry
-- system at all (carriable=false, no config). Num 4: the next fish is killed first, the way
-- a body is carried.
local kill_first = true

-- Round 4: killing the fish in the same moment it was made carriable lost the carriable
-- state. A shot iguana in the hand reports carriable=true, state 5, with no script call at
-- all (the game does it for dead animals). So now: kill, wait for the death, THEN make it
-- carriable, then hand it over.
local function make_carriable(h: string)
    if kill_first and dying ~= h then
        local okk = native("ENTITY::SET_ENTITY_HEALTH", "h,i32,u64,u64,b,b->", h, 0,
            "0x0000000000000000", "0x0000000000000000", false, false)
        log("fish killed first: call ok=" .. tostring(okk))
        dying, dying_for = h, 0.0
        return
    end
    dying = nil
    local ped = player()
    if ped then
        local _, px, py, pz = native("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
        local _, fx, fy, fz = native("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
        if type(px) == "number" and type(fx) == "number" then
            log(string.format("fish is %.1f m from me (%.1f m lower)", math.sqrt((px - fx) ^ 2 + (py - fy) ^ 2), pz - fz))
        end
    end
    local ok1 = native("ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,i32,b->", h, 0, true)
    local ok2 = native("TASK::TASK_CARRIABLE", "h,u32,h,i32,i32->", h, STYLES[style], NONE, 0, 0)
    log(string.format("made carriable: flag_ok=%s carriable_ok=%s", tostring(ok1), tostring(ok2)))
    ready, ready_for = h, 0.0
end

local function hand_over(h: string)
    local ped = player()
    if not ped then return end
    local config = STYLES[style]
    local ok1 = native("ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,i32,b->", h, 0x20000, true)
    local ok2 = native("TASK::TASK_CARRIABLE", "h,u32,h,i32,i32->", h, config, ped, 0, 0)
    log(string.format("HAND OVER style %d (0x%08X): flag_ok=%s carriable_ok=%s", style, config, tostring(ok1), tostring(ok2)))
end

local function spawn()
    local ped = player()
    if not ped or waiting then return end
    remove_fish()
    local ok_c, x, y, z = native("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    local ok_f, fx, fy = native("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", ped)
    if not ok_c or type(x) ~= "number" then return end
    if not ok_f or type(fx) ~= "number" then fx, fy = 0, 1 end
    native("TASK::_REQUEST_CARRIABLE_CONFIG", "u32,h->", STYLES[style], ped)
    waiting = true
    local id = director:spawn_async({ model = FISH, x = x - fx * 0.5, y = y - fy * 0.5, z = z, snap_ground = false, search_radius = 3.0, timeout_ms = 8000 },
        function(h: string?, err: string?)
            waiting = false
            if not h then
                log("fish did NOT appear: " .. tostring(err))
                return
            end
            fish, pending, pending_for = h, h, 0.0
            log("fish appeared")
        end)
    log(string.format("asked for a fish, style %d: request=%d", style, id))
    if id == 0 then waiting = false end
end

local function pending_tick(dt: number)
    local h = pending
    if not h then return end
    pending_for += dt
    local ped = player()
    if not ped then return end
    local ok, loaded = pcall(vise.native.call, "TASK::_HAS_REQUESTED_CARRIABLE_CONFIG_LOADED", "u32,h->b", STYLES[style], ped)
    if (ok and loaded == true) or pending_for >= 3.0 then
        log(string.format("config loaded=%s after %.1fs", tostring(loaded), pending_for))
        pending = nil
        make_carriable(h)
    end
end

local function dying_tick(dt: number)
    local h = dying
    if not h then return end
    dying_for += dt
    if dying_for >= 1.5 then
        local _, is_c = pcall(vise.native.call, "TASK::GET_IS_CARRIABLE_ENTITY", "h->b", h)
        local _, st = pcall(vise.native.call, "ENTITY::GET_CARRIABLE_ENTITY_STATE", "h->i32", h)
        log("dead fish by itself: carriable=" .. tostring(is_c) .. " state=" .. tostring(st))
        make_carriable(h)
    end
end

local function ready_tick(dt: number)
    local h = ready
    if not h then return end
    ready_for += dt
    if ready_for >= 0.5 then
        ready = nil
        local _, is_c = pcall(vise.native.call, "TASK::GET_IS_CARRIABLE_ENTITY", "h->b", h)
        local _, st = pcall(vise.native.call, "ENTITY::GET_CARRIABLE_ENTITY_STATE", "h->i32", h)
        local _, dd = pcall(vise.native.call, "ENTITY::IS_ENTITY_DEAD", "h->b", h)
        log("before hand-over: carriable=" .. tostring(is_c) .. " state=" .. tostring(st) .. " dead=" .. tostring(dd))
        hand_over(h)
    end
end

local function watch_tick(dt: number)
    watch -= dt
    local h = fish
    if watch > 0 or not h then return end
    watch = 0.5
    local _, exists = pcall(vise.native.call, "ENTITY::DOES_ENTITY_EXIST", "h->b", h)
    local _, deadf = pcall(vise.native.call, "ENTITY::IS_ENTITY_DEAD", "h->b", h)
    local ped = player()
    local carrying: any = "?"
    if ped then _, carrying = pcall(vise.native.call, "ENTITY::_GET_IS_CARRYING_SOMETHING", "h->b", ped) end
    local state = string.format("exists=%s dead=%s player_carrying=%s", tostring(exists), tostring(deadf), tostring(carrying))
    if state ~= last_state then
        last_state = state
        log("state: " .. state)
    end
end

-- Round 2: the spawned fish became carriable but never reached the hand. So ask the game
-- what it uses itself: whenever the player carries something (a real catch), log the
-- game's answers about it. The signature of _GET_CURRENT_OPTIMAL_CARRY_CONFIG is a guess.
local seen_carry: string? = nil
local spy = 0.0
local function spy_tick(dt: number)
    spy -= dt
    if spy > 0 then return end
    spy = 0.25
    local ped = player()
    if not ped then return end
    local ok, e = pcall(vise.native.call, "PED::_GET_FIRST_ENTITY_PED_IS_CARRYING", "h->h", ped)
    if not ok or not valid(e) then seen_carry = nil return end
    if e == seen_carry then return end
    seen_carry = e
    local function q(name: string, sig: string, ...: any): string
        local okq, v = pcall(vise.native.call, name, sig, ...)
        if not okq then return "ERR" end
        return if type(v) == "number" then string.format("0x%08X", v % 0x100000000) else tostring(v)
    end
    log("CARRYING something: carriable=" .. q("TASK::GET_IS_CARRIABLE_ENTITY", "h->b", e)
        .. " state=" .. q("ENTITY::GET_CARRIABLE_ENTITY_STATE", "h->i32", e)
        .. " type=" .. q("ENTITY::_GET_CARRIABLE_ENTITY_CARRY_TYPE", "h->i32", e)
        .. " optimal(thing)=" .. q("ENTITY::_GET_CURRENT_OPTIMAL_CARRY_CONFIG", "h->u32", e)
        .. " optimal(me)=" .. q("ENTITY::_GET_CURRENT_OPTIMAL_CARRY_CONFIG", "h->u32", ped)
        .. " flag20000=" .. q("ENTITY::_GET_ENTITY_CARRYING_FLAG", "h,i32->b", e, 0x20000)
        .. " dead=" .. q("ENTITY::IS_ENTITY_DEAD", "h->b", e))
end

vise.on_tick(function(dt: number)
    pcall(spy_tick, dt)
    pcall(function() director:tick(dt) end)
    if select(2, pcall(vise.input.just_pressed, "NUMPAD8")) == true then
        spawn()
    elseif select(2, pcall(vise.input.just_pressed, "NUMPAD9")) == true then
        style = style % #STYLES + 1
        log(string.format("---- style %d (0x%08X) ----", style, STYLES[style]))
    elseif select(2, pcall(vise.input.just_pressed, "NUMPAD4")) == true then
        kill_first = not kill_first
        log("kill the fish first: " .. tostring(kill_first))
    elseif select(2, pcall(vise.input.just_pressed, "NUMPAD7")) == true then
        remove_fish()
    end
    pending_tick(dt)
    dying_tick(dt)
    ready_tick(dt)
    watch_tick(dt)
end)

vise.on_unload(function()
    remove_fish()
end)

log("loaded: Num 8 fish in my hand, Num 9 next style (4), Num 7 remove the fish")
