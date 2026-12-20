-- reel_leonida/game/cooler_prop: the cooler as an object in the world.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- The prop is a cooler of the game's own (see MODEL). Tried in game 2026-12-18
-- (research/cooler-prop): VISE's create call queues the object and gives no handle, so it
-- is found again by model near the spot; a prompt on it shows on Y and reads.
--
-- Carrying is the game's own (research/carry-native, tried in game 2026-12-18): load a
-- carry style, mark the cooler carriable, then name the player as its carrier. With style
-- 0x0D46CA60 the character holds it in both hands and the game draws its own THROW and
-- PUT DOWN (hold) prompts and does the put-down itself. The game offers no PICK UP of its
-- own on a prop made this way, so the mod's prompt asks for the pick-up.
--
-- What is in the cooler lives in inventory/cooler and the save. This file is only the box.

local Guard = require("reel_leonida/game/guard")

local M = {}

-- The fishing hangout's cooler: lidded, full of ice, and the one the keep-fish clips are
-- written for (game/cooler_store). 02a is the same cooler in another finish. Before
-- 2026-12-19 this was prop_am_con_bag_player_fish_cooler_01a, which has no ice and no clips.
local MODEL = "prop_am_coolbox_02b"   -- research may swap it, see set_model
local FEET = 1.0                      -- the player's position is this far above the ground
-- The tackle box's one-hand carry (Yought, 2026-12-20: the two-hands-in-front carry
-- 0x0D46CA60 cannot run, jump or swim). Being tried in game.
local STYLE = 0x61097DE2
-- The game's carry table (research/carry-internals) gives the old fish-cooler prop a carry of its own,
-- 0x2DF6A720, most likely the "med_fish_cooler" animations. Untried in game.
M.STYLE_BOX, M.STYLE_OWN = 0x0D46CA60, 0x2DF6A720
local NO_ONE = string.rep("\0", 16)
local FIND_EVERY, FIND_FOR = 0.25, 10.0
local STYLE_WAIT = 3.0                -- seconds to wait for the carry style to load
local HAND_AFTER = 0.15               -- seconds between marking the cooler and handing it over
-- Bending down for it: the game's own two-handed pick-up of a light box from the ground
-- (clip list read from the game files 2026-12-20: rf_enter 0.80 s, rf_base 3.47 s). The
-- cooler goes to the hands at GRAB, when they are down at it. GRAB is a first guess.
local LIFT_DICT = "gameplay@interaction_prop@pickup@med_box_light@default@stand@2h@ground"
local LIFT_ENTER, LIFT_BASE = "rf_enter", "rf_base"
local LIFT_ENTER_FOR = 0.80
local GRAB = 1.5
-- One-hand carries bend down with the tackle box's own pick-up (clip list read from the
-- game files 2026-12-20: lf_enter 0.70 s, rf_base 3.10 s; rf_enter's length is assumed).
-- "set" is the carry's animation set (carrydata, read 2026-12-20): the fish-carry plugin
-- shifts what is carried there. Untried on a prop.
local ONE_HAND_LIFT = "gameplay@interaction_prop@pickup@med_tacklebox@ground@lh"
local WAYS: { [number]: { dict: string, grab: number, set: number? } } = {
    [0x61097DE2] = { dict = ONE_HAND_LIFT, grab = 1.2, set = 0x24E5868F },   -- tackle box
    [0x2DF6A720] = { dict = ONE_HAND_LIFT, grab = 1.2, set = 0xA19499DC },   -- fish cooler's own
}
local shift = { 0.0, 0.0, 0.0 }        -- metres the carried cooler is shifted in the walking hand
local run = { 0.0, 0.0, -0.12 }        -- the same at a run (tucked under the arm); a first guess
local fade, sent_k = 1.0, 1.0         -- 1 = the walking shift, 0 = the run's
local RUN_SPEED = 2.8                 -- metres a second; a guess at where the tuck starts
local FADE_RATE = 8.0                 -- per second
local REST = 2.0                      -- seconds after a put-down before the cooler is swapped
local CARRY_SETTLE = 1.5              -- seconds after a pick-up before "not carrying" counts

local call = Guard.call

local entity: string? = nil
local carried = false
local asked: { x: number, y: number, z: number, t: number, wait: number, heading: number? }? = nil
local dead: { [string]: boolean } = {}   -- removed coolers; the game still finds them for a moment
local ready = false                      -- the cooler has been marked carriable
local style_for = 0.0
local carried_for = 0.0
local handing: number? = nil             -- seconds since the cooler was marked for a pick-up
local from_trunk: any? = nil             -- the trunk spot the cooler is being lifted out of
local lid_shut: any? = nil               -- { spot, t }: the lid to shut a moment after the lift
local lift_base = false                  -- the second clip of the bend has been started
local resting: number? = nil             -- seconds since a carried cooler was put down
local fastened: string? = nil            -- the vehicle the cooler is fastened to (see M.fasten)
local fasten_said: string? = nil
local pickable = true                    -- false while the game must not offer to pick it up

local function valid(h: any): boolean
    return type(h) == "string" and vise.native.handle_valid(h)
end

local function key(): string
    return vise.mm3_64(MODEL)
end

-- "none", "coming" (asked for, not there yet), "down" or "carried".
function M.state(): string
    if entity then return if carried or handing then "carried" else "down" end
    return if asked then "coming" else "none"
end

function M.entity(): string?
    return entity
end

-- Where the cooler is, or nil.
function M.pos(): (number?, number?, number?)
    local h = entity
    if not h then return nil, nil, nil end
    local x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
    if type(x) ~= "number" then return nil, nil, nil end
    return x, y, z
end

function M.remove()
    local h = entity
    if h then
        dead[h] = true
        call("ENTITY::DELETE_ENTITY", "buf->", buffer.fromstring(h))
    end
    entity, carried, asked, ready = nil, false, nil, false
    fastened = nil
end

-- Asks the game for a cooler on the ground `ahead` metres in front of the player (to the
-- player's right when `side` is true). False when the game would not take the request.
function M.place(ped: string, ahead: number, side: boolean?): boolean
    M.remove()
    local x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    if type(x) ~= "number" then return false end
    local fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", ped)
    if type(fx) ~= "number" or type(fy) ~= "number" then fx, fy = 0, 1 end
    if side then fx, fy = fy, -fx end
    local px, py, pz = x + fx * ahead, y + fy * ahead, z - FEET
    if call("VISE::_CREATE_OBJECT", "u64,v3,b->i32", key(), px, py, pz, true) ~= 1 then return false end
    asked = { x = px, y = py, z = pz, t = 0.0, wait = 0.0 }
    return true
end

-- Asks the game for the cooler where it was left (the cooler's own position and heading,
-- as M.pos and M.heading gave them).
function M.place_at(x: number, y: number, z: number, heading: number?): boolean
    M.remove()
    if call("VISE::_CREATE_OBJECT", "u64,v3,b->i32", key(), x, y, z, true) ~= 1 then return false end
    asked = { x = x, y = y, z = z, t = 0.0, wait = 0.0, heading = heading }
    return true
end

-- RESEARCH 2026-12-20: a carried cooler's STORAGE line at an open trunk is greyed out, and
-- a dead fish with a dead animal's carrying flags is offered STOW there. This sets those
-- flags (64-bit mask texts) on the cooler, to see whether one of them is "can be stowed".
function M.research_flags(masks: { string }, on: boolean): boolean
    local h = entity
    if not h then return false end
    for _, m in masks do
        call("ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,u64,b->", h, m, on)
    end
    return true
end

-- FIRST TRY 2026-12-20, unseen in game. A cooler set down on a boat's deck rides along by
-- physics alone and rattles about (Yought: "rickety, at best"), so a cooler that rests on a
-- vehicle is fastened to it where it stands, and let go for a pick-up.
-- The offset is worked out for a level vehicle; the turn is the difference of the two
-- headings, given in radians as headings are in this game (how the attach native reads a
-- turn is not known for certain: VISE's body_prop measures it rather than assume).
-- FIRST TRY 2026-12-20, unseen in game. The game offers no STOW for a carried cooler at a
-- trunk (greyed out with every carry and with a dead animal's flags), so a cooler put down
-- behind a vehicle is taken into it: fastened a step in from where the player stands, at
-- about trunk-floor height, facing the way the vehicle faces. How far in and how high are
-- guesses, the same for every vehicle.
local LOAD_REACH, LOAD_BEHIND, LOAD_ASIDE = 4.5, 1.2, 1.3
local LOAD_IN, LOAD_UP = 1.0, 0.5
local load: { veh: string, right: number, ahead: number, up: number, front: boolean? }? = nil

local function apply_load(): string?
    local h, l = entity, load
    if not h or not l then return nil end
    if not valid(l.veh) or call("ENTITY::DOES_ENTITY_EXIST", "h->b", l.veh) == false then
        load = nil
        return "cooler's vehicle is gone"
    end
    call("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->", h, l.veh, -1,
        l.right, l.ahead, l.up, 0.0, 0.0, if l.front then math.pi else 0.0, false, false, true, false, 2)
    local held = call("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "h,h->b", h, l.veh)
    if held == true then fastened = l.veh end
    if l.hide then call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, false) end
    return string.format("cooler loaded into a vehicle: fastened %s at right %.2f ahead %.2f up %.2f",
        tostring(held), l.right, l.ahead, l.up)
end

export type Spot = { veh: string, right: number, ahead: number, up: number, front: boolean?, hide: boolean? }

-- The place in the vehicle the player stands behind, or nil and why not.
-- A named bone of a vehicle in the vehicle's own frame (right, ahead, up), nil when it has none.
local function bone_at(veh: string, name: string): (number?, number?, number?)
    local okh, hash = pcall(vise.anim.hash, name)
    if not okh or type(hash) ~= "number" then return nil, nil, nil end
    if hash >= 0x80000000 then hash -= 0x100000000 end
    local idx = call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", veh, hash)
    if type(idx) ~= "number" or idx < 0 then return nil, nil, nil end
    local x, y, z = call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", veh, idx)
    if type(x) ~= "number" then return nil, nil, nil end
    local lx, ly, lz = call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3", veh, x, y, z)
    if type(lx) ~= "number" or type(ly) ~= "number" or type(lz) ~= "number" then return nil, nil, nil end
    return lx, ly, lz
end

-- Where a vehicle takes the cooler, read from the vehicle itself (Yought, 2026-12-20: "where the
-- cooler should be loaded from, and where it should sit, in every car", and no motorcycles).
-- In game (log, a mid-engined car): the `boot` bone is the hinge of the STORAGE lid wherever it
-- is (ahead +1.26 on that car, its front), `bonnet` is the engine cover, and the lid is door 5
-- at either end. So: a car with a boot bone loads at the boot's end; anything else takes no cooler.
--   lid trunk: the cooler sits past the hinge toward that end, under the lid, and is hidden
--     while it is in there (a shallow trunk cannot hold it without it showing through).
--   tailgate (the hinge is at the very end of the model): on the bed just inside it, in view.
export type Place = { sign: number, ahead: number, up: number, hide: boolean }
local LID_IN, LID_DOWN = 0.45, 0.40     -- metres past the hinge and below it (guesses)
local BED_IN, BED_UP = 0.55, 0.05       -- metres inside a tailgate and above its hinge (guesses)
local GATE_AT = 0.45                    -- a hinge this close to the model's end is a tailgate
local places: { [string]: Place | false } = {}
local reasons: { [string]: string } = {}   -- by model: read once per kind of car

local function model_ends(model: any): (number?, number?)
    local lo, hi = buffer.create(0x20), buffer.create(0x20)
    local ok = pcall(vise.native.call, "MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", model, lo, hi)
    if not ok then return nil, nil end
    local back, front = buffer.readf32(lo, 4), buffer.readf32(hi, 4)
    if back ~= back or front ~= front or back > -0.5 or front < 0.5 or back < -15 or front > 15 then return nil, nil end
    return back, front
end

function M.trunk_place(veh: string): (Place?, string)
    local model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", veh)
    local key = tostring(model)
    local known = places[key]
    if known ~= nil then return (if known then known else nil), reasons[key] or "known" end
    local why = "read"
    local place: Place? = nil
    if call("VEHICLE::IS_THIS_MODEL_A_CAR", "u64->b", model) ~= true then
        why = "not a car"
    else
        local _, by, bz = bone_at(veh, "boot")
        if not by or not bz or math.abs(by) < 0.3 then
            why = "no trunk lid on this model"
        else
            local sign = if by > 0 then 1 else -1
            local back, front = model_ends(model)
            local to_end = if back and front then math.abs((if sign > 0 then front else back) - by) else nil
            if to_end and to_end < GATE_AT then
                place = { sign = sign, ahead = by - sign * BED_IN, up = bz + BED_UP, hide = false }
                why = string.format("tailgate at %.2f, %.2f from the end", by, to_end)
            else
                local inward = if to_end then math.min(LID_IN, to_end * 0.5) else LID_IN
                place = { sign = sign, ahead = by + sign * inward, up = bz - LID_DOWN, hide = true }
                why = string.format("lid hinge at %.2f, %s from the end", by, if to_end then string.format("%.2f", to_end) else "?")
            end
        end
    end
    places[key] = place or false
    reasons[key] = why
    return place, why
end

local FIND_FLAGS = { 71, 70, 127, 100359, 7, 6, 4, 2, 0, 65535 }
local found_with: string? = nil
local FIND_REACH = 7.0
local RAY_REACH = 5.0
local ray_last, ray_logs = "", 0

-- RESEARCH 2026-12-20: no lookup finds a parked car that is not the player's. Every 2 s with
-- no vehicle found: which single search flag (bit 0..30, and all bits) makes either search
-- answer, and what the game's prompt and interaction targets are. Logged when it changes.
local probe_wait, probe_last = 6, ""
local function describe(h: any): string
    if not valid(h) then return "none" end
    local isv = call("ENTITY::IS_ENTITY_A_VEHICLE", "h->b", h)
    return "entity, vehicle " .. tostring(isv) .. ", model " .. tostring(call("ENTITY::GET_ENTITY_MODEL", "h->u64", h))
end
local function probe_find(ped: string, px: number, py: number, pz: number)
    probe_wait += 1          -- called about three times a second
    if probe_wait < 7 then return end
    probe_wait = 0
    local out: { string } = {}
    for _, name in { "VEHICLE::GET_CLOSEST_VEHICLE", "VEHICLE::GET_RANDOM_VEHICLE_IN_SPHERE" } do
        -- 71 found the player's own car: 71 with one more bit, and every bit but one
        local with, without = {}, {}
        for bit = 0, 30 do
            local one = bit32.lshift(1, bit)
            local ok, found = pcall(vise.native.call, name, "v3,f32,u64,i32->h", px, py, pz, 12.0, 0, bit32.bor(71, one))
            if ok and valid(found) then table.insert(with, tostring(bit)) end
            ok, found = pcall(vise.native.call, name, "v3,f32,u64,i32->h", px, py, pz, 12.0, 0, 0x7FFFFFFF - one)
            if ok and valid(found) then table.insert(without, tostring(bit)) end
        end
        table.insert(out, name .. " 71+bit [" .. table.concat(with, ",") .. "] all-but-bit [" .. table.concat(without, ",") .. "]")
    end
    local okp, pt = pcall(vise.native.call, "PLAYER::_GET_PROMPT_TARGET_ENTITY", "->h")
    table.insert(out, "prompt target " .. (if okp then describe(pt) else "call failed"))
    local hb = buffer.create(0x20)
    local oki, got = pcall(vise.native.call, "PLAYER::GET_PLAYER_INTERACTION_TARGET_ENTITY", "i32,buf,b,b->b", 0, hb, false, false)
    table.insert(out, "interaction target " .. tostring(oki) .. " " .. tostring(got) .. " " .. describe(buffer.readstring(hb, 0, 16)))
    local text = table.concat(out, "; ")
    if text ~= probe_last then
        probe_last = text
        vise.log("[reel] research: find probe: " .. text)
    end
end

local function behind(ped: string): (Spot?, string?)
    local px, py, pz = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    if type(px) ~= "number" then return nil, nil end
    -- Search flags 71 only found the player's own car (in game 2026-12-20: "no vehicle near the
    -- player" beside parked and traffic cars). The other values are tried in turn; the one that
    -- answers is logged so the list can be cut down.
    local veh: any = nil
    local how = ""
    for _, name in { "VEHICLE::GET_CLOSEST_VEHICLE", "VEHICLE::GET_RANDOM_VEHICLE_IN_SPHERE" } do
        for _, flags in FIND_FLAGS do
            local ok, found = pcall(vise.native.call, name, "v3,f32,u64,i32->h", px, py, pz, FIND_REACH, 0, flags)
            if ok and valid(found) then
                veh, how = found, name .. " flags " .. tostring(flags)
                break
            end
        end
        if veh then break end
    end
    if not veh then
        -- the entity the game's own prompt is on (the trunk's OPEN, a door's ENTER)
        local ok, found = pcall(vise.native.call, "PLAYER::_GET_PROMPT_TARGET_ENTITY", "->h")
        if ok and valid(found) and call("ENTITY::IS_ENTITY_A_VEHICLE", "h->b", found) == true then
            veh, how = found, "the game's prompt target"
        end
    end
    if not veh then
        -- the entity the game says the player faces or engages (this is how buyers are read)
        local hb = buffer.create(16)
        local ok, got = pcall(vise.native.call, "PLAYER::GET_PLAYER_INTERACTION_TARGET_ENTITY", "i32,buf,b,b->b", 0, hb, false, false)
        local found = buffer.tostring(hb)
        if ok and got == true and valid(found) and call("ENTITY::IS_ENTITY_A_VEHICLE", "h->b", found) == true then
            veh, how = found, "the game's interaction target"
        end
    end
    if not veh then
        -- a ray from the player the way they face: what it hits first, if that is a vehicle.
        -- The searches above never answer for a car that is not the player's (in game 2026-12-20).
        local fpx, fpy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", ped)
        if type(fpx) == "number" and type(fpy) == "number" then
            local note: { string } = {}
            for _, mask in { 2, -1 } do
                for _, up in { -0.2, 0.3, -0.6 } do
                    local okr, ray = pcall(vise.native.call, "SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE",
                        "v3,v3,i32,h,i32->i32", px, py, pz + up, px + fpx * RAY_REACH, py + fpy * RAY_REACH, pz + up, mask, ped, 7)
                    if okr and type(ray) == "number" then
                        local hit, at, normal, ent = buffer.create(16), buffer.create(32), buffer.create(32), buffer.create(32)
                        local okg, status = pcall(vise.native.call, "SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32",
                            ray, hit, at, normal, ent, false)
                        local found = buffer.readstring(ent, 0, 16)
                        local isv = valid(found) and call("ENTITY::IS_ENTITY_A_VEHICLE", "h->b", found) == true
                        table.insert(note, string.format("mask %d up %.1f: ray %s status %s hit %d entity %s vehicle %s", mask, up,
                            tostring(ray), if okg then tostring(status) else "failed", buffer.readu32(hit, 0), tostring(valid(found)), tostring(isv)))
                        if isv then
                            veh, how = found, "a ray, mask " .. tostring(mask)
                            break
                        end
                    else
                        table.insert(note, "mask " .. tostring(mask) .. ": ray call failed")
                    end
                end
                if veh then break end
            end
            local text = table.concat(note, "; ")
            if text ~= ray_last and ray_logs < 12 then
                ray_last = text
                ray_logs += 1
                vise.log("[reel] research: rays: " .. text)
            end
        end
    end
    if not veh then probe_find(ped, px, py, pz) end
    if veh and how ~= found_with then
        found_with = how
        vise.log("[reel] research: vehicle found by " .. how)
    end
    if not veh then return nil, "no vehicle near the player" end
    if call("PED::IS_PED_ON_SPECIFIC_VEHICLE", "h,h->b", ped, veh) == true then return nil, nil end   -- a deck: see fasten
    local vx, vy, vz = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", veh, true)
    local fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", veh)
    if type(vx) ~= "number" or type(fx) ~= "number" then return nil, nil end
    local dx, dy = px - vx, py - vy
    local right, ahead = dx * fy - dy * fx, dx * fx + dy * fy
    if math.abs(ahead) < LOAD_BEHIND or math.abs(right) > LOAD_ASIDE then
        return nil, string.format("the player is not at an end of the vehicle (right %.2f ahead %.2f)", right, ahead)
    end
    local place, read = M.trunk_place(veh)
    if not place then
        return nil, "this vehicle takes no cooler (" .. read .. "; model " .. tostring(call("ENTITY::GET_ENTITY_MODEL", "h->u64", veh)) .. ")"
    end
    if (ahead > 0) ~= (place.sign > 0) then return nil, "the trunk of this vehicle is at the other end" end
    return { veh = veh, right = 0.0, ahead = place.ahead, up = place.up, front = place.sign > 0, hide = place.hide }, nil
end

-- Call when the player has put the cooler down. Nil when it stays where it is.
function M.try_load(ped: string): string?
    if not entity or carried then return nil end
    local spot, why = behind(ped)
    if not spot then return if why then "cooler not loaded: " .. why else nil end
    load = spot
    return apply_load()
end

-- RESEARCH 2026-12-20: where a vehicle's trunk is. A mid-engined car has it at the front,
-- and a cooler loaded at the back sat through the engine cover (Yought's screenshot). This
-- lists the vehicle's bones that answer to likely names, in the vehicle's own frame
-- (right, ahead, up), for the log.
local BONE_NAMES = { "boot", "bonnet", "trunk", "frunk", "storage", "storage_boot", "storage_trunk", "storage_bonnet",
    "boot_storage", "trunk_storage", "luggage", "cargo", "bed", "tailgate", "engine", "petrolcap", "petroltank",
    "exhaust", "chassis", "bodyshell", "seat_dside_f", "seat_pside_f", "seat_dside_r", "door_dside_f", "bumper_f",
    "bumper_r", "windscreen", "windscreen_r", "wheel_lf", "wheel_lr", "misc_a", "misc_b", "extra_1", "platelight",
    "overheat", "interiorlight", "attach_male", "attach_female", "storage_1", "storage_01", "inventory", "stash" }
function M.vehicle_bones(veh: string): string
    local out: { string } = {}
    for _, name in BONE_NAMES do
        local okh, hash = pcall(vise.anim.hash, name)
        if okh and type(hash) == "number" then
            if hash >= 0x80000000 then hash -= 0x100000000 end
            local idx = call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", veh, hash)
            if type(idx) == "number" and idx >= 0 then
                local x, y, z = call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", veh, idx)
                local lx, ly, lz = nil, nil, nil
                if type(x) == "number" then
                    lx, ly, lz = call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3", veh, x, y, z)
                end
                if type(lx) == "number" and type(ly) == "number" and type(lz) == "number" then
                    table.insert(out, string.format("%s#%d %.2f %.2f %.2f", name, idx, lx, ly, lz))
                else
                    table.insert(out, string.format("%s#%d ?", name, idx))
                end
            end
        end
    end
    local model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", veh)
    return "model " .. tostring(model) .. " place " .. select(2, M.trunk_place(veh)) .. ": " .. (if #out > 0 then table.concat(out, "; ") else "no bone by these names")
end

-- While the cooler is carried: the trunk spot of the vehicle the player stands behind.
function M.trunk_spot(ped: string): (Spot?, string?)
    if not entity or not carried then return nil, nil end
    return behind(ped)
end

-- The storage lid (door 5 at whichever end it is: seen in game on a front trunk) opened or shut, and the
-- player turned to face the way the vehicle faces.
function M.trunk_lid(spot: Spot, open: boolean, ped: string?)
    if open then
        call("VEHICLE::SET_VEHICLE_DOOR_OPEN", "h,i32,b,b->", spot.veh, 5, false, false)
    else
        call("VEHICLE::SET_VEHICLE_DOOR_SHUT", "h,i32,b->", spot.veh, 5, false)
    end
    if ped then
        local vh = call("ENTITY::GET_ENTITY_HEADING", "h->f32", spot.veh)
        if type(vh) == "number" then
            call("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, if spot.front then vh + math.pi else vh)
        end
    end
end

-- The carried cooler goes from the hand into the vehicle: a new cooler is made at the
-- spot and fastened there when it turns up (tick gives "found").
function M.load_now(spot: Spot): boolean
    local vx, vy, vz = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", spot.veh, true)
    local fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", spot.veh)
    local vh = call("ENTITY::GET_ENTITY_HEADING", "h->f32", spot.veh)
    if type(vx) ~= "number" or type(fx) ~= "number" then return false end
    local x = vx + spot.right * fy + spot.ahead * fx
    local y = vy - spot.right * fx + spot.ahead * fy
    local heading = if type(vh) == "number" then (if spot.front then vh + math.pi else vh) else nil
    if not M.place_at(x, y, vz + spot.up, heading) then return false end
    load = spot
    return true
end

function M.loaded(): boolean
    return load ~= nil
end

function M.fastened(): boolean
    return fastened ~= nil
end

-- Returns nil when there is nothing to do, else a line for the log.
function M.fasten(ped: string): string?
    local h = entity
    if not h or carried or handing or fastened then return nil end
    if load then return apply_load() end   -- a swapped-in cooler goes back into the vehicle
    local x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
    if type(x) ~= "number" then return nil end
    local ok, veh = pcall(vise.native.call, "VEHICLE::GET_CLOSEST_VEHICLE", "v3,f32,u64,i32->h", x, y, z, 15.0, 0, 71)
    local why: string? = nil
    local touching: any = nil
    if not ok or not valid(veh) then
        why = "no vehicle found near it (" .. tostring(veh) .. ")"
    else
        -- "Touching" read false for a cooler at rest on a deck (in game 2026-12-20), so
        -- this also counts: the player stands on that vehicle with the cooler at their feet.
        touching = call("ENTITY::IS_ENTITY_TOUCHING_ENTITY", "h,h->b", h, veh)
        local aboard = false
        if touching ~= true and call("PED::IS_PED_ON_SPECIFIC_VEHICLE", "h,h->b", ped, veh) == true then
            local px, py, pz = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
            aboard = type(px) == "number" and (px - x) ^ 2 + (py - y) ^ 2 < 2.5 ^ 2 and math.abs(pz - FEET - z) < 0.6
        end
        if touching ~= true and not aboard then
            why = "the nearest vehicle is not touching it and the player is not aboard beside it"
        end
    end
    if why then
        -- said once per reason, to find out why a cooler on a deck is not fastened
        if why ~= fasten_said then
            fasten_said = why
            return "cooler not fastened: " .. why
        end
        return nil
    end
    fasten_said = nil
    local vx, vy, vz = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", veh, true)
    local fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", veh)
    local ch = call("ENTITY::GET_ENTITY_HEADING", "h->f32", h)
    local vh = call("ENTITY::GET_ENTITY_HEADING", "h->f32", veh)
    if type(vx) ~= "number" or type(fx) ~= "number" or type(ch) ~= "number" or type(vh) ~= "number" then return nil end
    local dx, dy, dz = x - vx, y - vy, z - vz
    local right, ahead = dx * fy - dy * fx, dx * fx + dy * fy
    local turn = ch - vh
    call("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->", h, veh, -1,
        right, ahead, dz, 0.0, 0.0, turn, false, false, true, false, 2)
    local held = call("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "h,h->b", h, veh)
    if held == true then fastened = veh end
    return string.format("cooler on a vehicle: fastened %s at right %.2f ahead %.2f up %.2f turn %.2f rad",
        tostring(held), right, ahead, dz, turn)
end

function M.unfasten()
    local h = entity
    if h and fastened then call("ENTITY::DETACH_ENTITY", "h,b,b->", h, true, true) end
    if h and load and load.hide then call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, true) end
    fastened, load = nil, nil
end

function M.heading(): number?
    local h = entity
    if not h then return nil end
    local heading = call("ENTITY::GET_ENTITY_HEADING", "h->f32", h)
    return if type(heading) == "number" then heading else nil
end

-- Research: use another prop from the next place() on.
function M.set_model(name: string)
    M.remove()
    MODEL = name
end

-- Research (2026-12-19): mark the cooler carriable now, which brings up the game's own
-- unlabelled pick-up on it, and give that prompt (interaction slot 2) a label by hash, to
-- find out whether it can be the PICK UP of a stacked pair like a body's.
function M.research_label(label: number): string
    local h = entity
    if not h or carried then return "no cooler down" end
    call("ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,i32,b->", h, 0, true)
    call("TASK::TASK_CARRIABLE", "h,u32,h,i32,i32->", h, STYLE, NO_ONE, 0, 0)
    resting = nil
    local t = {}
    for slot = 0, 3 do
        table.insert(t, tostring(call("ENTITY::_GET_ENTITY_INTERACTION_ENABLED", "h,i32->b", h, slot)))
    end
    if label ~= 0 then
        call("ENTITY::_SET_ENTITY_INTERACTION_PROMPT", "h,i32,u32->", h, 2, label)
    else
        call("ENTITY::_CLEAR_ENTITY_INTERACTION_SLOT_PROMPT", "h,i32->", h, 2)   -- back to the game's default
    end
    return "slots " .. table.concat(t, " ")
end

-- Research: carry the cooler with another style from the next pick-up on.
function M.set_style(style: number)
    if style == STYLE then return end
    STYLE = style
    ready, style_for = false, 0.0   -- load the new style and mark the cooler again
end

-- Out of a trunk: the game's own remove-from-storage motion (rf_enter 0.67 s, rf_base 4.27 s).
local TRUNK_LIFT = "gameplay@interaction_prop@veh_storage@storage@no_tg_60cm@med_box_no_handles@remove@stand@lh"
local TRUNK_GRAB, TRUNK_ENTER_FOR, LID_SHUT_AFTER = 1.6, 0.67, 1.2   -- grab and shut times are guesses

local function lift(): (string, number)
    if from_trunk then return TRUNK_LIFT, TRUNK_GRAB end
    local w = WAYS[STYLE]
    if w then return w.dict, w.grab end
    return LIFT_DICT, GRAB
end

-- Research: the carried cooler sits this much higher (metres, negative = lower) in a
-- one-hand carry. False when the style has no known animation set.
local function send_shift(k: number)
    local w = WAYS[STYLE]
    if not w or not w.set then return end
    sent_k = k
    for slot = 0, 1 do   -- the set's other four slots are empty (carrydata)
        Guard.try("events.emit", vise.events.emit, "reel_leonida.fish_carry.pose",
            string.format("0x%08X %d %.3f %.3f %.3f 0 0 0", w.set, slot, run[1] + (shift[1] - run[1]) * k, run[2] + (shift[2] - run[2]) * k, run[3] + (shift[3] - run[3]) * k))
    end
end

function M.set_drop(x: number, y: number, z: number): boolean
    local w = WAYS[STYLE]
    if not w or not w.set then return false end
    if fade < 0.5 then run = { x, y, z } else shift = { x, y, z } end   -- the one in use now
    send_shift(fade)
    return true
end

-- The shift in use now, and whether it is the run's.
function M.drop(): (number, number, number, boolean)
    local s = if fade < 0.5 then run else shift
    return s[1], s[2], s[3], fade < 0.5
end

-- At a run the game tucks a one-hand carry under the arm, and the shift that puts the
-- walking hand on the handle would hang the cooler below the arm there (Yought,
-- 2026-12-20). The shift fades out at a run and back in at a walk.
local function run_fade(dt: number, ped: string)
    local speed = call("ENTITY::GET_ENTITY_SPEED", "h->f32", ped)
    local want = if type(speed) == "number" and speed > RUN_SPEED then 0.0 else 1.0
    if fade < want then fade = math.min(want, fade + dt * FADE_RATE)
    elseif fade > want then fade = math.max(want, fade - dt * FADE_RATE) end
    if math.abs(fade - sent_k) >= 0.05 or (fade == want and sent_k ~= fade) then send_shift(fade) end
end

function M.style(): number
    return STYLE
end

-- Hands the cooler to the player: the game plays its own pick-up and carry. False when
-- there is no cooler down, it is not ready yet, or the game refused. The cooler is only
-- marked carriable here, at the pick-up: once marked, the game draws an unlabelled
-- pick-up of its own on it, beside the mod's prompt (in game 2026-12-19; switching the
-- game's interaction slots off did not take it away).
function M.pick_up(ped: string): boolean
    local h = entity
    if not h or carried or not ready or handing then return false end
    -- in a trunk it stays fastened (and hidden) until the hand takes it; the lid opens first
    from_trunk = if load and load.hide ~= nil and fastened then load else nil
    if from_trunk then M.trunk_lid(from_trunk, true, ped) else M.unfasten() end
    call("ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,i32,b->", h, 0, true)
    call("TASK::TASK_CARRIABLE", "h,u32,h,i32,i32->", h, STYLE, NO_ONE, 0, 0)
    if Guard.off("TASK::TASK_CARRIABLE") then return false end
    handing = 0.0
    lift_base = false
    -- face it, then bend down for it
    local cx, cy = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
    local px, py = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    if not from_trunk and type(cx) == "number" and type(px) == "number" then
        call("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, math.atan2(-(cx - px), cy - py))
    end
    Guard.try("anim.play", vise.anim.play, ped, (lift()), LIFT_ENTER, { blend_in = 0.2, blend_out = 0.0, auto_request = true })
    return true
end

-- Whether the game may pick the cooler up. Off while a fish is in the hand: on the
-- hangout cooler the game drew a pick-up of its own beside STORE FISH, and taking it
-- dropped the fish (2026-12-19). Clearing the carriable mark is the try; whether that
-- takes the game's prompt away is not yet seen in game.
function M.set_pickable(on: boolean)
    pickable = on
end

-- Loads the carry style for a cooler that has just turned up.
local function make_ready(dt: number, ped: string)
    local h = entity
    if not h or ready or carried then return end
    if style_for == 0 then
        call("TASK::_REQUEST_CARRIABLE_CONFIG", "u32,h->", STYLE, ped)
        local t = {}
        for i = 0, 3 do
            table.insert(t, tostring(call("ENTITY::_GET_ENTITY_INTERACTION_ENABLED", "h,i32->b", h, i)))
        end
        vise.log("[reel] new cooler, not marked carriable; the game's interaction slots: " .. table.concat(t, " "))
    end
    style_for += dt
    local loaded = call("TASK::_HAS_REQUESTED_CARRIABLE_CONFIG_LOADED", "u32,h->b", STYLE, ped)
    if loaded ~= true and style_for < STYLE_WAIT then return end
    ready = true
    style_for = 0.0
end

-- A cooler that has been carried stays marked, so once it has been put down and has come
-- to rest it is swapped for a new one in the same place.
local function swap()
    local h = entity
    if not h then return end
    local x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
    local heading = call("ENTITY::GET_ENTITY_HEADING", "h->f32", h)
    if type(x) ~= "number" then return end
    if call("VISE::_CREATE_OBJECT", "u64,v3,b->i32", key(), x, y, z, true) ~= 1 then return end
    dead[h] = true
    call("ENTITY::DELETE_ENTITY", "buf->", buffer.fromstring(h))
    entity, carried, ready = nil, false, false
    asked = { x = x, y = y, z = z, t = 0.0, wait = 0.0, heading = if type(heading) == "number" then heading else nil }
end

-- Call every tick with the player. Returns "found" on the tick the asked-for cooler turns
-- up, "picked_up" when the player took it with a prompt of the game's own, "put_down" when the player has let go of a carried cooler (the game's PUT DOWN or
-- THROW), "lost" when it never came or is gone from the world, else nil.
function M.tick(dt: number, ped: string?): string?
    local a = asked
    if a and not entity then
        a.t += dt
        a.wait -= dt
        if a.wait > 0 then return nil end
        a.wait = FIND_EVERY
        for _, mission in { true, false } do
            local ok, h = pcall(vise.native.call, "OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h",
                a.x, a.y, a.z, 3.0, key(), 0, mission)
            if ok and valid(h) and not dead[h] then
                entity, asked, carried, ready, style_for = h, nil, false, false, 0.0
                fastened = nil
                handing, resting = nil, nil
                if a.heading then call("ENTITY::SET_ENTITY_HEADING", "h,f32->", h, a.heading) end
                -- A new cooler hangs where it was made until something touches it (seen in
                -- game 2026-12-20, a hand's width above the ground): a push down wakes it.
                if load then apply_load() else call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", h, 0.0, 0.0, -1.0) end
                return "found"
            end
        end
        if a.t >= FIND_FOR then
            asked = nil
            return "lost"
        end
        return nil
    end
    local h = entity
    if h and call("ENTITY::DOES_ENTITY_EXIST", "h->b", h) == false then
        entity, carried, ready = nil, false, false
        return "lost"
    end
    if h and ped then
        make_ready(dt, ped)
        if carried and WAYS[STYLE] then run_fade(dt, ped) end
        local ls = lid_shut
        if ls then
            ls.t -= dt
            if ls.t <= 0 then
                lid_shut = nil
                M.trunk_lid(ls.spot, false, nil)
            end
        end
        local hd = handing
        if hd then
            hd += dt
            handing = hd
            if not lift_base and hd >= (if from_trunk then TRUNK_ENTER_FOR else LIFT_ENTER_FOR) then
                lift_base = true
                Guard.try("anim.play", vise.anim.play, ped, (lift()), LIFT_BASE, { blend_in = 0.0, blend_out = 0.3, auto_request = true })
            end
            if hd >= math.max(HAND_AFTER, select(2, lift())) then
                handing = nil
                Guard.try("anim.stop", vise.anim.stop, ped, (lift()), LIFT_BASE, 0.3)
                if from_trunk then
                    lid_shut = { spot = from_trunk, t = LID_SHUT_AFTER }
                    from_trunk = nil
                    M.unfasten()
                end
                call("ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,i32,b->", h, 0x20000, true)
                call("TASK::TASK_CARRIABLE", "h,u32,h,i32,i32->", h, STYLE, ped, 0, 0)
                carried, carried_for = true, 0.0
                end
        end
        local r = resting
        if r and not carried then
            r += dt
            resting = r
            if r >= REST then
                resting = nil
                swap()
                return nil
            end
        end
        if not carried and call("PED::_GET_FIRST_ENTITY_PED_IS_CARRYING", "h->h", ped) == h then
            carried, carried_for, resting = true, CARRY_SETTLE, nil
            if load and load.hide then call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, true) end
            fastened, load = nil, nil
            return "picked_up"
        end
        if carried then
            carried_for += dt
            if carried_for >= CARRY_SETTLE
                and call("ENTITY::_GET_IS_CARRYING_SOMETHING", "h->b", ped) == false then
                carried = false
                resting = 0.0
                return "put_down"
            end
        end
    end
    return nil
end

return M
