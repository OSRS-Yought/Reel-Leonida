-- reel_leonida_carcass_test.luau: RESEARCH TEST, not part of the mod.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- Question: can a fish be made a dead small animal the game carries by itself (PICK UP,
-- THROW / DROP, STOW in the trunk), like the iguana?
-- The game data names a set of per-entity carrying flags (CCarryingFlags: 1 carried on
-- foot, 3 can be dropped, 4 carried when dead, 12 carried when dead if ambient), and the
-- natives ENTITY::_GET_ENTITY_CARRYING_FLAG / _SET_ENTITY_CARRYING_FLAG read and set them.
-- The game itself calls the setter with 64-bit MASKS (recordings: 0x8 off = "can be
-- dropped" off, 0x200020000, 0x40000000, bit 50), so a flag's number is its bit.
-- A hooked fish is made by a script (not ambient), so flag 4 may be all it lacks.
--
-- Num 6: a dead iguana appears at your feet (the reference: does a script-made one get
--        PICK UP?) and its flags are logged.
-- Num 9: a dead mackerel appears at your feet, next way each press:
--        1 all the iguana's flags, 2 flags 1,3,4,25, 3 flags 1,3,4,32, 4 flags 1,3,4,12.
-- Round 4: Num 9 always uses way 1 and hands the fish over by itself with the current
-- style once it is carriable.
-- Num 5: hand the last fish to you with a carry style of our choice (round 2: with every
--        iguana flag the game still shoulders a mackerel like a deer, so the style comes
--        from the fish's own data; before the flags the carry system refused a fish).
-- Num 3: next style for Num 5 (1 one hand at the side, 2 two hands in front, 3 beer hold, 4 the iguana's).
-- Num 2: Yought's idea (2026-12-19): a dead iguana the game carries its own small-animal
--        way, with a posed mackerel pinned to it. Num 4 hides / shows the iguana.
--        Num 0: next bone of the iguana the fish is pinned to.
-- Num 8: log the flags of what you carry, or else of what you face.
-- Num 7: remove what this test made.
-- Draws nothing on screen. Log lines start with [reel-carcass].

local NpcDirector = require("npc_director")

local FISH = "0xC70D3751ADB2F360"   -- vise-validate: model-hash; Atlantic Spanish mackerel
local IGUANA = "0xF5AFAB9D3DC3D199" -- vise-validate: model-hash; green iguana (recorded 2026-12-18)
-- Round 1 (2026-12-19): flags 1,3,4,12 set as bits made a dead mackerel carriable, but
-- with the BIG animal carry. A script-made iguana has 1,2,3,4,8,9,10,25,32 (and is carried
-- as a small animal), so the small carry is probably flag 25 or 32.
local WANTS = {
    { 1, 2, 3, 4, 8, 9, 10, 25, 32 },
    { 1, 3, 4, 25 },
    { 1, 3, 4, 32 },
    { 1, 3, 4, 12 },
}
local WAY_NAME = { "all the iguana's flags", "1,3,4 + 25", "1,3,4 + 32", "1,3,4,12 (round 1: big carry)" }

local function log(s: string) vise.log("[reel-carcass] " .. s) end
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
local function bit(i: number): string
    local digits = table.create(16, "0")
    digits[16 - i // 4] = string.format("%X", 2 ^ (i % 4))
    return "0x" .. table.concat(digits)
end
local function q(name: string, sig: string, ...: any): string
    local ok, v = pcall(vise.native.call, name, sig, ...)
    return if ok then tostring(v) else "?"
end

local function flags(e: string): string
    local on = {}
    for i = 0, 63 do
        local ok, v = pcall(vise.native.call, "ENTITY::_GET_ENTITY_CARRYING_FLAG", "h,u64->b", e, bit(i))
        if ok and v == true then table.insert(on, tostring(i)) end
    end
    return "[" .. table.concat(on, ",") .. "]"
end

local function report(what: string, e: string)
    log(what .. ": model=" .. q("ENTITY::GET_ENTITY_MODEL", "h->u64", e)
        .. " dead=" .. q("ENTITY::IS_ENTITY_DEAD", "h->b", e)
        .. " carriable=" .. q("TASK::GET_IS_CARRIABLE_ENTITY", "h->b", e)
        .. " state=" .. q("ENTITY::GET_CARRIABLE_ENTITY_STATE", "h->u32", e)
        .. " type=" .. q("ENTITY::_GET_CARRIABLE_ENTITY_CARRY_TYPE", "h->i32", e)
        .. " flags " .. flags(e))
    local ped = player()
    local function hex(v: any): string
        return if type(v) == "number" then string.format("0x%08X", v % 4294967296) else tostring(v)
    end
    local function opt(who: string, n: number): string
        local ok, v = pcall(vise.native.call, "ENTITY::_GET_CURRENT_OPTIMAL_CARRY_CONFIG", "h,i32->i32", who, n)
        return if ok then hex(v) else "?"
    end
    log(what .. ": best carry style, asked of it (0/1/2) " .. opt(e, 0) .. " " .. opt(e, 1) .. " " .. opt(e, 2)
        .. (if ped then ", asked of you (0/1/2) " .. opt(ped, 0) .. " " .. opt(ped, 1) .. " " .. opt(ped, 2) else ""))
end

local function kill(e: string)
    native("ENTITY::SET_ENTITY_HEALTH", "h,i32,u64,u64,b,b->", e, 0,
        "0x0000000000000000", "0x0000000000000000", false, false)
end

local function set_flags(e: string, w: number)
    for _, i in WANTS[w] do
        native("ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,u64,b->", e, bit(i), true)
    end
end

-- Style 4 = what the game answers as the best carry for an iguana (0xF0B34B1B, logged
-- 2026-12-19); for the shouldered mackerel it answers 0xC51A6018.
local STYLES = { 0x54715E90, 0x0D46CA60, 0x89406FF3, 0xF0B34B1B }
local style = 3   -- round 3: the fish ended up hanging from the hand after a style 3 hand-over
local auto = false -- (round 4; no key any more) -- Num 9 fish: handed over by itself once the game calls it carriable
local last_fish: string? = nil

local function style_loaded(): boolean
    local ped = player()
    if not ped then return false end
    pcall(vise.native.call, "TASK::_REQUEST_CARRIABLE_CONFIG", "u32,h->", STYLES[style], ped)
    return select(2, pcall(vise.native.call, "TASK::_HAS_REQUESTED_CARRIABLE_CONFIG_LOADED", "u32,h->b", STYLES[style], ped)) == true
end

local function hand_over()
    local ped, f = player(), last_fish
    if not ped or not f or not valid(f) then log("no fish to hand over") return end
    local cfg = STYLES[style]
    native("TASK::_REQUEST_CARRIABLE_CONFIG", "u32,h->", cfg, ped)
    local _, loaded = native("TASK::_HAS_REQUESTED_CARRIABLE_CONFIG_LOADED", "u32,h->b", cfg, ped)
    native("ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,u64,b->", f, bit(17), true)
    local ok = native("TASK::TASK_CARRIABLE", "h,u32,h,i32,i32->", f, cfg, ped, 0, 0)
    log(string.format("hand over style %d (0x%08X): loaded=%s call=%s", style, cfg, tostring(loaded), tostring(ok)))
end

local director = NpcDirector.Director.new({ default_cleanup_mode = "delete" })
local made: { string } = {}
type Job = { e: string, what: string, t: number, kill_at: number?, flag_at: number?, said: number, given: boolean? }
local jobs: { Job } = {}

local function spawn(model: string, what: string, w: number)
    local ped = player()
    if not ped then return end
    local ok_c, x, y, z = native("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    local ok_f, fx, fy = native("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", ped)
    if not ok_c or type(x) ~= "number" then return end
    if not ok_f or type(fx) ~= "number" then fx, fy = 0, 1 end
    log(what .. " asked for, way " .. w .. " (" .. WAY_NAME[w] .. ")")
    director:spawn_async({ model = model, x = x + fx * 1.2, y = y + fy * 1.2, z = z, snap_ground = false, search_radius = 3.0, timeout_ms = 8000 },
        function(h: string?, err: string?)
            if not h then log(what .. " did NOT appear: " .. tostring(err)) return end
            table.insert(made, h)
            if what == "fish" then last_fish = h end
            report(what .. " new", h)
            local job: Job = { e = h, what = what, t = 0.0, kill_at = nil, flag_at = nil, said = 0 }
            if what == "fish" then set_flags(h, w) end
            job.kill_at = 1.0
            report(what .. " after way " .. w, h)
            table.insert(jobs, job)
        end)
end

-- Fish on an iguana.
local POSE_DICT = "gameplay@sports@fishing@shore@unhook@fish_med@mackerel@idle_dead"
local ATTACH_SIG = "h,h,i32,v3,v3,b,b,b,b,i32->"
local BONES = { -1, 0, 1, 2, 4, 8, 12 }
local bone_i = 1
local carrier: string? = nil
local rider: string? = nil
-- Num 4 cycles how the iguana is hidden (2026-12-19: plain invisible also hid the fish
-- pinned to it): 0 shown, 1 invisible + fish told to stay visible, 2 see-through (alpha 0).
local hide = 0
local repin = 0.0

local function pin_rider(quiet: boolean?)
    local c, r = carrier, rider
    if not c or not r or not valid(c) or not valid(r) then return end
    native("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", r, false, false, false)
    local ok = native("ENTITY::ATTACH_ENTITY_TO_ENTITY", ATTACH_SIG, r, c, BONES[bone_i], 0, 0, 0, 0, 0, 0, false, false, false, false, 2)
    if not quiet then log("fish pinned to the iguana, bone " .. BONES[bone_i] .. ": " .. tostring(ok)) end
end

local function pose_rider()
    local r = rider
    if not r or not valid(r) then return end
    if select(2, pcall(vise.anim.is_playing, r, POSE_DICT, "idle")) == true then return end
    pcall(vise.anim.play, r, POSE_DICT, "idle", { loop = false, hold_last_frame = true, start_phase = 0.5, rate = 0.05, blend_in = 0, auto_request = true })
end

local function apply_hide(quiet: boolean?)
    local c, r = carrier, rider
    if not c or not valid(c) then return end
    native("ENTITY::SET_ENTITY_VISIBLE", "h,b->", c, hide ~= 1)
    if hide == 2 then
        native("ENTITY::SET_ENTITY_ALPHA", "h,i32,b->", c, 0, false)
    else
        native("ENTITY::RESET_ENTITY_ALPHA", "h->", c)
    end
    if r and valid(r) then
        native("ENTITY::SET_ENTITY_VISIBLE", "h,b->", r, true)
        if hide == 2 then native("ENTITY::SET_ENTITY_ALPHA", "h,i32,b->", r, 255, false) end
    end
    if not quiet then log("iguana hide way " .. hide) end
end

local function fish_on_iguana()
    local ped = player()
    if not ped then return end
    local ok_c, x, y, z = native("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    local ok_f, fx, fy = native("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", ped)
    if not ok_c or type(x) ~= "number" then return end
    if not ok_f or type(fx) ~= "number" then fx, fy = 0, 1 end
    carrier, rider = nil, nil
    log("fish on an iguana asked for")
    director:spawn_async({ model = IGUANA, x = x + fx * 1.2, y = y + fy * 1.2, z = z, snap_ground = false, search_radius = 3.0, timeout_ms = 8000 },
        function(h: string?, err: string?)
            if not h then log("iguana did NOT appear: " .. tostring(err)) return end
            table.insert(made, h)
            carrier = h
            kill(h)
            pin_rider()
        end)
    director:spawn_async({ model = FISH, x = x + fx * 1.2, y = y + fy * 1.2, z = z, snap_ground = false, search_radius = 3.0, timeout_ms = 8000 },
        function(h: string?, err: string?)
            if not h then log("fish did NOT appear: " .. tostring(err)) return end
            table.insert(made, h)
            rider = h
            pin_rider()
            pose_rider()
        end)
end

local function remove_all()
    carrier, rider = nil, nil
    for _, h in made do
        if valid(h) then native("ENTITY::DELETE_ENTITY", "buf->", buffer.fromstring(h)) end
    end
    if #made > 0 then log("removed") end
    made, jobs = {}, {}
end

local function report_target()
    local ped = player()
    if not ped then return end
    local ok, e = native("PED::_GET_FIRST_ENTITY_PED_IS_CARRYING", "h->h", ped)
    if ok and valid(e) then report("CARRYING", e) return end
    local buf = buffer.create(16)
    local ok2, hit = native("PLAYER::GET_PLAYER_INTERACTION_TARGET_ENTITY", "i32,buf,b,b->b", 0, buf, false, false)
    local t = buffer.tostring(buf)
    if ok2 and hit == true and valid(t) then report("FACING", t) return end
    log("nothing carried and nothing faced")
end

local function pressed(key: string): boolean
    return select(2, pcall(vise.input.just_pressed, key)) == true
end

vise.on_tick(function(dt: number)
    pcall(function() director:tick(dt) end)
    for _, j in jobs do
        j.t += dt
        if not valid(j.e) then continue end
        if j.kill_at and j.t >= j.kill_at then
            j.kill_at = nil
            kill(j.e)
            report(j.what .. " killed late", j.e)
        end
        -- Round 5: the iguana's style was not loaded yet at the hand-over (loaded=false) and
        -- the fish went to the shoulder: so ask for it early and wait until it is there.
        if auto and j.what == "fish" and not j.given and j.t > 1.5 and style_loaded()
            and select(2, pcall(vise.native.call, "TASK::GET_IS_CARRIABLE_ENTITY", "h->b", j.e)) == true then
            j.given = true
            log(string.format("carriable after %.1f s", j.t))
            last_fish = j.e
            hand_over()
        end
        -- Two more looks, in case the game changes something once the animal is dead.
        if j.what == "fish" and not j.given and j.t > 12 and j.said == 2 then
            j.said = 3
            log("still waiting: style loaded=" .. tostring(style_loaded()))
        end
        if (j.said == 0 and j.t >= 3.0) or (j.said == 1 and j.t >= 8.0) then
            j.said += 1
            report(j.what .. " at " .. math.floor(j.t) .. " s", j.e)
        end
    end
    repin += dt
    if repin >= 0.5 and carrier and rider and valid(carrier) and valid(rider) then
        repin = 0.0
        if select(2, pcall(vise.native.call, "ENTITY::IS_ENTITY_ATTACHED", "h->b", rider)) ~= true then pin_rider(true) end
        pose_rider()
        if hide ~= 0 then apply_hide(true) end
    end
    if pressed("NUMPAD2") then
        fish_on_iguana()
    elseif pressed("NUMPAD0") then
        bone_i = bone_i % #BONES + 1
        pin_rider()
    elseif pressed("NUMPAD6") then
        spawn(IGUANA, "iguana", 1)
    elseif pressed("NUMPAD9") then
        spawn(FISH, "fish", 1)
    elseif pressed("NUMPAD4") then
        hide = (hide + 1) % 3
        apply_hide()
    elseif pressed("NUMPAD5") then
        hand_over()
    elseif pressed("NUMPAD3") then
        style = style % #STYLES + 1
        log("style " .. style)
        local ped = player()
        if ped then native("TASK::_REQUEST_CARRIABLE_CONFIG", "u32,h->", STYLES[style], ped) end
    elseif pressed("NUMPAD8") then
        report_target()
    elseif pressed("NUMPAD7") then
        remove_all()
    end
end)

vise.on_unload(function()
    remove_all()
end)

log("loaded: Num 6 iguana, Num 9 fish (next way), Num 8 report, Num 7 remove")
