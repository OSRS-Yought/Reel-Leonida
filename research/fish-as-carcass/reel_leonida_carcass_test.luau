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
--        1 nothing changed (control), 2 flags set then killed at once,
--        3 flags set while alive, killed a second later, 4 killed, flags set a second later.
-- Num 8: log the flags of what you carry, or else of what you face.
-- Num 7: remove what this test made.
-- Draws nothing on screen. Log lines start with [reel-carcass].

local NpcDirector = require("npc_director")

local FISH = "0xC70D3751ADB2F360"   -- vise-validate: model-hash; Atlantic Spanish mackerel
local IGUANA = "0xF5AFAB9D3DC3D199" -- vise-validate: model-hash; green iguana (recorded 2026-12-18)
local WANT = { 1, 3, 4, 12 }
local WAY_NAME = { "control", "flags, killed at once", "flags, killed a second later", "killed, flags a second later" }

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
end

local function kill(e: string)
    native("ENTITY::SET_ENTITY_HEALTH", "h,i32,u64,u64,b,b->", e, 0,
        "0x0000000000000000", "0x0000000000000000", false, false)
end

local function set_flags(e: string)
    for _, i in WANT do
        native("ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,u64,b->", e, bit(i), true)
    end
end

local director = NpcDirector.Director.new({ default_cleanup_mode = "delete" })
local made: { string } = {}
local way = 0
type Job = { e: string, what: string, t: number, kill_at: number?, flag_at: number?, said: number }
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
            report(what .. " new", h)
            local job: Job = { e = h, what = what, t = 0.0, kill_at = nil, flag_at = nil, said = 0 }
            if w == 2 then set_flags(h) kill(h)
            elseif w == 3 then set_flags(h) job.kill_at = 1.0
            elseif w == 4 then kill(h) job.flag_at = 1.0
            else kill(h) end
            report(what .. " after way " .. w, h)
            table.insert(jobs, job)
        end)
end

local function remove_all()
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
        if j.flag_at and j.t >= j.flag_at then
            j.flag_at = nil
            set_flags(j.e)
            report(j.what .. " flags set late", j.e)
        end
        -- Two more looks, in case the game changes something once the animal is dead.
        if (j.said == 0 and j.t >= 3.0) or (j.said == 1 and j.t >= 8.0) then
            j.said += 1
            report(j.what .. " at " .. math.floor(j.t) .. " s", j.e)
        end
    end
    if pressed("NUMPAD6") then
        spawn(IGUANA, "iguana", 1)
    elseif pressed("NUMPAD9") then
        way = way % #WAY_NAME + 1
        spawn(FISH, "fish", way)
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
