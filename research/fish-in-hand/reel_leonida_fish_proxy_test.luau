-- reel_leonida_fish_proxy_test.luau: RESEARCH TEST, not part of the mod.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- The game's carry system refuses a fish (live or dead: research/fish-in-hand, rounds 1-4)
-- but takes a prop (the cooler). So: carry a small prop the game's own way and pin the fish
-- to that prop. The game then draws its own THROW / DROP / PUT DOWN for the prop.
--
-- Num 8: fish in my hand (through the small prop).
-- Num 9: next carry style (1 one hand at the side, 2 two hands in front, 3 shoulder, 4 beer).
-- Num 4: hide or show the small prop (shown at first, to see what happens).
-- Num 5: pin the fish to the player instead of to the prop (for the next Num 8).
-- Num 3: next hidden grip (1 fishing hook, 2 bottle, 3 beer) for the next Num 8.
-- Num 0: pick what to tune (x, y, z, pitch, roll, yaw); Num + / Num -: change it.
-- Num 7: remove everything.
-- Draws nothing on screen. Log lines start with [reel-proxy].

local NpcDirector = require("npc_director")

local FISH = "0xC70D3751ADB2F360" -- vise-validate: model-hash; Atlantic Spanish mackerel
-- The hidden grip the game really carries (Num 3 cycles). Round 1 used
-- prop_am_baits_frozen_01a: that is a shop freezer. 2 and 3 are the models the game
-- reported for a bottle / beer in the hand: does the grip's own model bring THROW?
local GRIPS: { any } = {
    vise.mm3_64("prop_am_fishing_rod_hook_01a"),
    "0x9DCC2C36E8914A93", -- vise-validate: model-hash; bottle in the hand
    "0x9636C37B92D8F2B4", -- vise-validate: model-hash; beer taken from a cooler
}
local grip = 1
-- Where the fish sits on the grip: x, y, z in metres, then pitch, roll, yaw in degrees.
-- Num 0 picks the value, Num + and Num - change it; the fish moves at once.
local OFF = { 0.0, 0.0, 0.0, 0.0, 0.0, 0.0 }
local OFF_NAME = { "x", "y", "z", "pitch", "roll", "yaw" }
local off_i = 1
-- Style 4: what _GET_CURRENT_OPTIMAL_CARRY_CONFIG answered for a beer in the hand
-- (2026-12-18). Whether that answer is usable as a style here is the question.
local STYLES = { 0x54715E90, 0x0D46CA60, 0xF381087C, 0x89406FF3 }
local NONE = string.rep("\0", 16)
local ATTACH_SIG = "h,h,i32,v3,v3,b,b,b,b,i32->"

local function log(s: string) vise.log("[reel-proxy] " .. s) end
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
local style = 4
local prop: string? = nil
local fish: string? = nil
local at: { number }? = nil       -- where the prop was asked for
local stage = "idle"              -- idle, wait, ready, handed
local stage_for = 0.0
local find_wait = 0.0
local hidden = false
local dead: { [string]: boolean } = {}
local watch, last_state = 0.0, ""
local fish_at = 0.0               -- seconds since the fish appeared
local kill = false                -- Num 6
local repin = 0.0
local to_body = false             -- Num 5: pin the fish to the player instead of the prop

local function remove_all()
    local p, f = prop, fish
    prop, fish, at, stage = nil, nil, nil, "idle"
    if f and valid(f) then native("ENTITY::DELETE_ENTITY", "buf->", buffer.fromstring(f)) end
    if p and valid(p) then
        dead[p] = true
        native("ENTITY::DELETE_ENTITY", "buf->", buffer.fromstring(p))
    end
    if p or f then log("removed") end
end

local function start()
    local ped = player()
    if not ped or stage == "wait" then return end
    remove_all()
    local ok_c, x, y, z = native("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    local ok_f, fx, fy = native("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", ped)
    if not ok_c or type(x) ~= "number" then return end
    if not ok_f or type(fx) ~= "number" then fx, fy = 0, 1 end
    local px, py, pz = x - fx * 0.6, y - fy * 0.6, z - 1.0
    native("TASK::_REQUEST_CARRIABLE_CONFIG", "u32,h->", STYLES[style], ped)
    local ok, queued = native("VISE::_CREATE_OBJECT", "u64,v3,b->i32", GRIPS[grip], px, py, pz, true)
    log(string.format("style %d grip %d: asked for the small prop: ok=%s queued=%s", style, grip, tostring(ok), tostring(queued)))
    if not ok or queued ~= 1 then return end
    at, stage, stage_for, find_wait = { px, py, pz }, "wait", 0.0, 0.0
    director:spawn_async({ model = FISH, x = px, y = py, z = z, snap_ground = false, search_radius = 3.0, timeout_ms = 8000 },
        function(h: string?, err: string?)
            if not h then log("fish did NOT appear: " .. tostring(err)) return end
            fish, fish_at = h, 0.0
            -- Round 3: the pinned fish went to the hand with the prop, then the kill took
            -- effect and the dead fish fell off. So it is no longer killed (Num 6 turns the
            -- kill back on), and a fish that comes loose is pinned again.
            if kill then
                native("ENTITY::SET_ENTITY_HEALTH", "h,i32,u64,u64,b,b->", h, 0,
                    "0x0000000000000000", "0x0000000000000000", false, false)
            end
            log("fish appeared; kill=" .. tostring(kill))
        end)
end

local function pin()
    local p, f = prop, fish
    if not p or not f then return end
    native("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", f, false, false, false)
    local ok_a
    local ped = player()
    if to_body and ped then
        ok_a = native("ENTITY::ATTACH_ENTITY_TO_ENTITY", ATTACH_SIG, f, ped, -1, 0.25, 0.05, -0.25, 0, 0, 0, false, false, false, false, 2)
    else
        ok_a = native("ENTITY::ATTACH_ENTITY_TO_ENTITY", ATTACH_SIG, f, p, -1, OFF[1], OFF[2], OFF[3], OFF[4], OFF[5], OFF[6], false, false, false, false, 2)
    end
    log("fish pinned to " .. (if to_body then "the player" else "the prop") .. ": " .. tostring(ok_a))
end

local function join()
    local p, ped = prop, player()
    if not p then return end
    pin()
    if ped then
        local _, loaded = pcall(vise.native.call, "TASK::_HAS_REQUESTED_CARRIABLE_CONFIG_LOADED", "u32,h->b", STYLES[style], ped)
        log(string.format("style 0x%08X loaded=%s", STYLES[style], tostring(loaded)))
    end
    local ok1 = native("ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,i32,b->", p, 0, true)
    local ok2 = native("TASK::TASK_CARRIABLE", "h,u32,h,i32,i32->", p, STYLES[style], NONE, 0, 0)
    log(string.format("prop made carriable: %s %s", tostring(ok1), tostring(ok2)))
    stage, stage_for = "ready", 0.0
end

local function hand_over()
    local p, ped = prop, player()
    if not p or not ped then return end
    local _, is_c = pcall(vise.native.call, "TASK::GET_IS_CARRIABLE_ENTITY", "h->b", p)
    local ok1 = native("ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,i32,b->", p, 0x20000, true)
    local ok2 = native("TASK::TASK_CARRIABLE", "h,u32,h,i32,i32->", p, STYLES[style], ped, 0, 0)
    log(string.format("HAND OVER style %d (0x%08X): prop carriable=%s flag_ok=%s carriable_ok=%s", style, STYLES[style],
        tostring(is_c), tostring(ok1), tostring(ok2)))
    stage = "handed"
end

local function stage_tick(dt: number)
    stage_for += dt
    if stage == "wait" then
        local a = at
        if a and not prop then
            find_wait -= dt
            if find_wait <= 0 then
                find_wait = 0.25
                for _, mission in { true, false } do
                    local ok, h = pcall(vise.native.call, "OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h",
                        a[1], a[2], a[3], 3.0, GRIPS[grip], 0, mission)
                    if ok and valid(h) and not dead[h] then
                        prop = h
                        if hidden then native("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, false) end
                        log(string.format("prop found after %.1fs", stage_for))
                        break
                    end
                end
            end
        end
        if fish then fish_at += dt end
        if prop and fish and fish_at >= 1.0 then
            join()
        elseif stage_for >= 10 then
            log("gave up: prop=" .. tostring(prop ~= nil) .. " fish=" .. tostring(fish ~= nil))
            remove_all()
        end
    elseif stage == "ready" and stage_for >= 0.5 then
        hand_over()
    elseif stage == "handed" and fish then
        repin -= dt
        if repin <= 0 then
            repin = 0.5
            local _, on = pcall(vise.native.call, "ENTITY::IS_ENTITY_ATTACHED", "h->b", fish)
            local _, dd = pcall(vise.native.call, "ENTITY::IS_ENTITY_DEAD", "h->b", fish)
            if on ~= true then
                log("fish came loose (dead=" .. tostring(dd) .. "); pinning it again")
                pin()
            end
        end
    end
end

local function watch_tick(dt: number)
    watch -= dt
    local p = prop
    if watch > 0 or not p then return end
    watch = 0.5
    local ped = player()
    local carrying: any = "?"
    if ped then
        local _, c = pcall(vise.native.call, "ENTITY::_GET_IS_CARRYING_SOMETHING", "h->b", ped)
        carrying = c
    end
    local _, p_ok = pcall(vise.native.call, "ENTITY::DOES_ENTITY_EXIST", "h->b", p)
    local f_ok: any = false
    if fish then
        local _, e = pcall(vise.native.call, "ENTITY::DOES_ENTITY_EXIST", "h->b", fish)
        f_ok = e
    end
    local state = string.format("prop=%s fish=%s player_carrying=%s", tostring(p_ok), tostring(f_ok), tostring(carrying))
    if state ~= last_state then
        last_state = state
        log("state: " .. state)
    end
end

-- Whatever the player carries (a bottle, a beer, an animal): log how the game holds it,
-- to find the style of an ordinary hand-held item. On the carried cooler
-- _GET_CURRENT_OPTIMAL_CARRY_CONFIG answered 0x2DF6A720.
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
    log("CARRYING model=" .. q("ENTITY::GET_ENTITY_MODEL", "h->u64", e)
        .. (if e == prop then " (my prop)" else "")
        .. " carriable=" .. q("TASK::GET_IS_CARRIABLE_ENTITY", "h->b", e)
        .. " state=" .. q("ENTITY::GET_CARRIABLE_ENTITY_STATE", "h->i32", e)
        .. " type=" .. q("ENTITY::_GET_CARRIABLE_ENTITY_CARRY_TYPE", "h->i32", e)
        .. " optimal=" .. q("ENTITY::_GET_CURRENT_OPTIMAL_CARRY_CONFIG", "h->u32", e)
        .. " dead=" .. q("ENTITY::IS_ENTITY_DEAD", "h->b", e))
end

vise.on_tick(function(dt: number)
    pcall(spy_tick, dt)
    pcall(function() director:tick(dt) end)
    if select(2, pcall(vise.input.just_pressed, "NUMPAD8")) == true then
        start()
    elseif select(2, pcall(vise.input.just_pressed, "NUMPAD9")) == true then
        style = style % #STYLES + 1
        log(string.format("---- style %d (0x%08X) ----", style, STYLES[style]))
    elseif select(2, pcall(vise.input.just_pressed, "NUMPAD4")) == true then
        hidden = not hidden
        if prop then native("ENTITY::SET_ENTITY_VISIBLE", "h,b->", prop, not hidden) end
        log("small prop hidden: " .. tostring(hidden))
    elseif select(2, pcall(vise.input.just_pressed, "NUMPAD6")) == true then
        kill = not kill
        log("kill the fish: " .. tostring(kill))
    elseif select(2, pcall(vise.input.just_pressed, "NUMPAD5")) == true then
        to_body = not to_body
        log("pin the fish to the player instead of the prop: " .. tostring(to_body))
    elseif select(2, pcall(vise.input.just_pressed, "NUMPAD3")) == true then
        grip = grip % #GRIPS + 1
        log(string.format("---- grip %d (for the next Num 8) ----", grip))
    elseif select(2, pcall(vise.input.just_pressed, "NUMPAD0")) == true then
        off_i = off_i % #OFF + 1
        log("tuning " .. OFF_NAME[off_i])
    elseif select(2, pcall(vise.input.just_pressed, "ADD")) == true
        or select(2, pcall(vise.input.just_pressed, "SUBTRACT")) == true then
        local up = select(2, pcall(vise.input.just_pressed, "ADD")) == true
        local step = if off_i <= 3 then 0.03 else 15.0
        OFF[off_i] += if up then step else -step
        log(string.format("OFFSET x=%.2f y=%.2f z=%.2f pitch=%.0f roll=%.0f yaw=%.0f", OFF[1], OFF[2], OFF[3], OFF[4], OFF[5], OFF[6]))
        if stage == "handed" or stage == "ready" then pin() end
    elseif select(2, pcall(vise.input.just_pressed, "NUMPAD7")) == true then
        remove_all()
    end
    stage_tick(dt)
    watch_tick(dt)
end)

vise.on_unload(function()
    remove_all()
end)

log("loaded v7: Num 8 fish in my hand, Num 9 style, Num 3 grip, Num 0 / + / - tune, Num 4 hide, Num 7 remove")
