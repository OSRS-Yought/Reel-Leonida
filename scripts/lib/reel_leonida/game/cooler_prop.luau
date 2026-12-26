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
local Spot = require("reel_leonida/game/cooler_spot")

local M = {}

-- The fishing hangout's cooler: lidded, full of ice, and the one the keep-fish clips are
-- written for (game/cooler_store). 02a is the same cooler in another finish. Before
-- 2026-12-19 this was prop_am_con_bag_player_fish_cooler_01a, which has no ice and no clips.
local MODEL = "prop_am_coolbox_02b"   -- research may swap it, see set_model
local FEET = 1.0                      -- the player's position is this far above the ground
-- The tackle box's one-hand carry (in game, 2026-12-20: the two-hands-in-front carry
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
local door_first: { t: number, swung: boolean, dict: string, playing: boolean }? = nil   -- the hand is opening a rear door before the lift
local from_trunk: any? = nil             -- the trunk spot the cooler is being lifted out of
local lid_shut: any? = nil               -- { spot, t }: the lid to shut a moment after the lift
local lift_base = false                  -- the second clip of the bend has been started
local resting: number? = nil             -- seconds since a carried cooler was put down
-- A cooler made anew gets a push down to wake it; on open ground one went "under the earth"
-- (in game, 2026-12-20). For a few seconds its height is watched and a fall puts it back.
local watch: { x: number, y: number, z: number, t: number }? = nil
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

-- The world as cooler_spot asks for it: one ray each, world, vehicles and objects (a boat's
-- deck and a pier are ground too), the player left out.
local SOLID = 1 + 2 + 16
local function ray(x1: number, y1: number, z1: number, x2: number, y2: number, z2: number, skip: string): (boolean?, number?, number?)
    local okr, r = pcall(vise.native.call, "SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE",
        "v3,v3,i32,h,i32->i32", x1, y1, z1, x2, y2, z2, SOLID, skip, 7)
    if not okr or type(r) ~= "number" then return nil, nil, nil end
    local hit, at, normal, ent = buffer.create(16), buffer.create(32), buffer.create(32), buffer.create(32)
    pcall(vise.native.call, "SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", r, hit, at, normal, ent, false)
    if buffer.readu32(hit, 0) == 0 then return false, nil, nil end
    return true, buffer.readf32(at, 8), buffer.readf32(normal, 8)
end
local function ground_under(x: number, y: number, feet: number, skip: string): (number?, number?)
    local hit, z, up = ray(x, y, feet + 1.2, x, y, feet - 1.5, skip)
    if hit ~= true then return nil, nil end
    return z, up
end
-- false also when the game gives no answer: a place that cannot be checked is not taken
local function nothing_between(x: number, y: number, z: number, cx: number, cy: number, cz: number, skip: string): boolean
    return ray(x, y, z, cx, cy, cz, skip) == false
end

-- Asks the game for a cooler beside the player, at the place cooler_spot picks. False when
-- the game would not take the request. (The two numbers after the ped are no longer read.)
local forget_load: () -> () = function() end   -- set below, where the vehicle load is kept
function M.place(ped: string, _ahead: number?, _side: boolean?): boolean
    M.remove()
    forget_load()   -- set down beside the player: no longer in a vehicle
    local x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    if type(x) ~= "number" then return false end
    local fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", ped)
    if type(fx) ~= "number" or type(fy) ~= "number" then fx, fy = 0, 1 end
    -- a flat, clear place with ground under the whole box; where none is found, the
    -- player's own spot, which has ground for certain (the two are pushed apart)
    local feet = z - FEET
    local spot, why = Spot.pick(function(gx: number, gy: number) return ground_under(gx, gy, feet, ped) end,
        function(cx: number, cy: number, cz: number) return nothing_between(x, y, z, cx, cy, cz, ped) end,
        x, y, feet, fx, fy)
    local px, py, pz = x, y, feet
    if spot then
        px, py, pz = spot.x, spot.y, spot.z
        vise.log(string.format("[reel] cooler set down: %s of the player (%.2f above the feet)", spot.name, spot.z - feet))
    else
        vise.log("[reel] cooler set down at the player's feet, no place around fits (" .. tostring(why) .. ")")
    end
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
-- physics alone and rattles about, so a cooler that rests on a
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

forget_load = function() load = nil end
local function apply_load(): string?
    local h, l = entity, load
    if not h or not l then return nil end
    if not valid(l.veh) or call("ENTITY::DOES_ENTITY_EXIST", "h->b", l.veh) == false then
        load = nil
        return "cooler's vehicle is gone"
    end
    call("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->", h, l.veh, -1,
        l.right, l.ahead, l.up, 0.0, 0.0, (l :: any).turn or (if l.front then math.pi else 0.0), false, false, true, false, 2)
    local held = call("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "h,h->b", h, l.veh)
    if held == true then fastened = l.veh end
    if l.hide then call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, false) end
    return string.format("cooler loaded into a vehicle: fastened %s at right %.2f ahead %.2f up %.2f",
        tostring(held), l.right, l.ahead, l.up)
end

-- side = reached over the side of an open bed; lower = the mod lowers (and raises) the tailgate;
-- key names the offer (the prompt is remade when it changes); pr, pa, pu = where the prompt goes.
export type Spot = { veh: string, right: number, ahead: number, up: number, front: boolean?, hide: boolean?,
    side: boolean?, lower: boolean?, deck: boolean?, aft: boolean?, high: boolean?, turn: number?, seat: number?, key: string?, pr: number?, pa: number?, pu: number? }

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

-- Where a vehicle takes the cooler, read from the vehicle itself: where it is loaded
-- from and where it sits, for every car, and no motorcycles.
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

local RAY_REACH = 5.0
local GATE_DOWN = 0.5   -- how far open (0..1) a tailgate counts as down
-- Beside an open bed the cooler goes over the side (in game, 2026-12-20). All guesses: how far
-- from the centre line the player stands, how far along the bed from the tailgate hinge.
local SIDE_MIN, SIDE_MAX, BED_LONG = 0.6, 2.4, 2.2
local SIDE_IN_MIN, SIDE_IN_MAX, SIDE_RIGHT = 0.45, 1.3, 0.2

-- A back seat: how far out from the car's side the offer reaches, how far along from the seat,
-- how far above the seat bone the cooler sits, how far from the car's side the player stands
-- and how far back of the seat (clear of the door, hinged ahead of it). All guesses.
local SEAT_REACH, SEAT_ALONG, SEAT_UP, SEAT_STAND, SEAT_BACK = 1.6, 0.9, -0.05, 0.75, 0.25
local SEAT_HIGH = 0.7   -- a place this far above the ground takes the waist-high reach (a guess)

local function half_width(veh: string): number?
    local model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", veh)
    local lo, hi = buffer.create(0x20), buffer.create(0x20)
    if not pcall(vise.native.call, "MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", model, lo, hi) then return nil end
    local half = (buffer.readf32(hi, 0) - buffer.readf32(lo, 0)) / 2
    if half ~= half or half < 0.5 or half > 2.0 then return nil end
    return half
end

-- Where the player stands in the vehicle's own frame: right, ahead.
local function stands(ped: string, veh: string): (number?, number?)
    local px, py = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    local vx, vy = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", veh, true)
    local fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", veh)
    if type(px) ~= "number" or type(vx) ~= "number" or type(fx) ~= "number" then return nil, nil end
    local dx, dy = px - vx, py - vy
    return dx * fy - dy * fx, dx * fx + dy * fy
end

local function gate_down(veh: string): boolean
    local gate = call("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO", "h,i32->f32", veh, 5)
    return type(gate) == "number" and gate >= GATE_DOWN
end
local UNSEEN_BELOW = 6.0
local lock_seen: any = nil
local seat_said: string? = nil

-- An open deck with no tailgate (a flatbed: seen in game 2026-12-20, "no load on this
-- truck"): a car with no `boot` bone. FIRST TRY. Beside or behind its rear half, three rays
-- straight down (vehicles only) a reach in from the edge: where they land on this vehicle
-- level with each other, between knee and chest height, that is a deck. All distances guesses.
local DECK_IN, DECK_LOW, DECK_HIGH = 0.7, 0.35, 1.5
local deck_said: string? = nil
function M.deck_spot(veh: string, right: number, ahead: number, pz: number): Spot?
    local half = half_width(veh)
    local vmodel = call("ENTITY::GET_ENTITY_MODEL", "h->u64", veh)
    local back = model_ends(vmodel)
    if not half or not back then return nil end
    local s = if right > 0 then 1 else -1
    local reach = math.max(half - DECK_IN, 0.0)
    local r: number, a: number, aft = 0.0, 0.0, false
    if math.abs(right) < half and ahead < back and ahead > back - 2.0 then
        r, a, aft = math.clamp(right, -reach, reach), back + DECK_IN, true
    elseif math.abs(right) >= half - 0.2 and math.abs(right) < half + 1.6 and ahead < -0.3 and ahead > back - 0.2 then
        r, a = s * reach, math.clamp(ahead, back + 0.5, -0.5)
    else
        return nil
    end
    local vx, vy, vz = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", veh, true)
    local fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", veh)
    if type(vx) ~= "number" or type(vy) ~= "number" or type(vz) ~= "number" or type(fx) ~= "number" or type(fy) ~= "number" then return nil end
    local lo: number?, hi: number? = nil, nil
    for _, o in { 0.0, 0.25, -0.25 } do
        local rx, ry = vx + r * fy + (a + o) * fx, vy - r * fx + (a + o) * fy
        local okr, ray = pcall(vise.native.call, "SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE",
            "v3,v3,i32,h,i32->i32", rx, ry, pz + 1.2, rx, ry, pz - 1.0, 2, NO_ONE, 7)
        if not okr or type(ray) ~= "number" then return nil end
        local hit, at, normal, ent = buffer.create(16), buffer.create(32), buffer.create(32), buffer.create(32)
        pcall(vise.native.call, "SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", ray, hit, at, normal, ent, false)
        local top = buffer.readf32(at, 8)
        if buffer.readu32(hit, 0) == 0 or top ~= top or buffer.readstring(ent, 0, 16) ~= veh then return nil end
        if not lo or top < lo then lo = top end
        if not hi or top > hi then hi = top end
    end
    if not lo or not hi then return nil end
    local above = hi - (pz - FEET)
    local said = string.format("model %s right %.2f ahead %.2f, %.2f above the feet, uneven by %.2f", tostring(vmodel), r, a, above, hi - lo)
    if said ~= deck_said then
        deck_said = said
        vise.log("[reel] research: deck under the reach: " .. said)
    end
    if hi - lo > 0.06 or above < DECK_LOW or above > DECK_HIGH then return nil end
    return { veh = veh, right = r, ahead = a, up = hi - vz + 0.02, front = false, hide = false, side = true, deck = true, aft = aft,
        key = "deck" .. (if aft then "0" else tostring(s)), pr = r, pa = a, pu = hi - vz + 0.45 }
end

local function behind(ped: string): (Spot?, string?)
    local px, py, pz = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    if type(px) ~= "number" then return nil, nil end
    -- The vehicle straight ahead of the player, by a ray at three heights (vehicles only, mask 2).
    -- In game 2026-12-20: GET_CLOSEST_VEHICLE and GET_RANDOM_VEHICLE_IN_SPHERE answer only for the
    -- player's own car, with every search flag and combination; the ray finds any car.
    local veh: any = nil
    local fpx, fpy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", ped)
    if type(fpx) == "number" and type(fpy) == "number" then
        for _, up in { -0.2, 0.3, -0.6 } do
            local okr, ray = pcall(vise.native.call, "SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE",
                "v3,v3,i32,h,i32->i32", px, py, pz + up, px + fpx * RAY_REACH, py + fpy * RAY_REACH, pz + up, 2, ped, 7)
            if okr and type(ray) == "number" then
                local hit, at, normal, ent = buffer.create(16), buffer.create(32), buffer.create(32), buffer.create(32)
                pcall(vise.native.call, "SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", ray, hit, at, normal, ent, false)
                local found = buffer.readstring(ent, 0, 16)
                if valid(found) and call("ENTITY::IS_ENTITY_A_VEHICLE", "h->b", found) == true then
                    veh = found
                    break
                end
            end
        end
    end
    -- VEHICLE::GET_CLOSEST_VEHICLE is NOT used: with no car of the player's own in the world
    -- (a fresh launch, 2026-12-20) it faults inside the game and the game crashes soon after.
    if not veh then return nil, "no vehicle near the player" end
    if call("PED::IS_PED_ON_SPECIFIC_VEHICLE", "h,h->b", ped, veh) == true then return nil, nil end   -- a deck: see fasten
    local vx, vy, vz = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", veh, true)
    local fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", veh)
    if type(vx) ~= "number" or type(fx) ~= "number" then return nil, nil end
    local dx, dy = px - vx, py - vy
    local right, ahead = dx * fy - dy * fx, dx * fx + dy * fy
    local place, read = M.trunk_place(veh)
    local lock = call("VEHICLE::GET_VEHICLE_DOOR_LOCK_STATUS", "h->i32", veh)
    if lock ~= lock_seen then
        lock_seen = lock
        vise.log("[reel] research: door lock status of the vehicle ahead: " .. tostring(lock))
    end
    local locked = lock == 2 or lock == 3 or lock == 4 or lock == 7 or lock == 10
    -- Beside a rear door of a car: onto the back seat (in game, 2026-12-20). FIRST TRY. The seat
    -- on the player's side, by the car's own seat bones; doors 2 and 3 are the rear ones as in
    -- earlier games (a guess).
    local half = half_width(veh)
    if half and math.abs(right) > half and math.abs(right) < half + SEAT_REACH then
        local name = if right < 0 then "seat_dside_r" else "seat_pside_r"
        local sx, sy, sz = bone_at(veh, name)
        if sx and sy and sz and (sx < 0) ~= (right < 0) then   -- a right-hand-drive car: the other bone
            name = if right < 0 then "seat_pside_r" else "seat_dside_r"
            sx, sy, sz = bone_at(veh, name)
        end
        -- only where that seat has a door of its own (a two-door car has the seat and no way in)
        local has_door = bone_at(veh, (string.gsub(name, "seat_", "door_"))) ~= nil
        if has_door and sx and sy and sz and (sx < 0) == (right < 0) and math.abs(ahead - sy) < SEAT_ALONG then
            local vmodel = call("ENTITY::GET_ENTITY_MODEL", "h->u64", veh)
            if call("VEHICLE::IS_THIS_MODEL_A_CAR", "u64->b", vmodel) == true then
                if locked then return nil, "this vehicle is locked (status " .. tostring(lock) .. ")" end
                local s = if right > 0 then 1 else -1
                -- Doors in game (2026-12-20: door 2 was the FRONT passenger's): 0 driver's, 1 behind
                -- the driver, 2 front passenger's, 3 behind the passenger, 4 bonnet, 5 boot.
                local door = if name == "seat_dside_r" then 1 else 3
                local said = string.format("%s at right %.2f ahead %.2f up %.2f, door %d", name, sx, sy, sz, door)
                if said ~= seat_said then
                    seat_said = said
                    vise.log("[reel] research: back seat " .. said)
                end
                return { veh = veh, right = sx, ahead = sy + 0.1, up = sz + SEAT_UP, front = false, hide = false,
                    high = type(vz) == "number" and vz + sz + SEAT_UP - (pz - FEET) > SEAT_HIGH, seat = door, key = "seat" .. tostring(s), pr = s * half, pa = sy, pu = sz + 0.6 }, nil
            end
        end
    end
    if not place and read == "no trunk lid on this model" then
        local deck = M.deck_spot(veh, right, ahead, pz)
        if deck then return deck, nil end
    end
    if not place then
        return nil, "this vehicle takes no cooler (" .. read .. "; model " .. tostring(call("ENTITY::GET_ENTITY_MODEL", "h->u64", veh)) .. ")"
    end
    -- Beside an open bed: over the side, tailgate left alone (in game, 2026-12-20).
    if not place.hide then
        local hinge = place.ahead + place.sign * BED_IN
        local along = (hinge - ahead) * place.sign    -- metres into the bed from the hinge
        if math.abs(right) >= SIDE_MIN and math.abs(right) <= SIDE_MAX and along > -0.2 and along < BED_LONG then
            local s = if right > 0 then 1 else -1
            local at = hinge - place.sign * math.clamp(along, SIDE_IN_MIN, SIDE_IN_MAX)
            return { veh = veh, right = s * SIDE_RIGHT, ahead = at, up = place.up, front = place.sign > 0, hide = false,
                side = true, key = "side" .. tostring(s), pr = s * 0.9, pa = at, pu = place.up + 0.5 }, nil
        end
    end
    if math.abs(ahead) < LOAD_BEHIND or math.abs(right) > LOAD_ASIDE then
        return nil, string.format("the player is not at an end of the vehicle or beside its bed (right %.2f ahead %.2f)", right, ahead)
    end
    if (ahead > 0) ~= (place.sign > 0) then return nil, "the trunk of this vehicle is at the other end" end
    -- A locked car keeps its trunk shut; an open bed takes the cooler whatever the locks say
    -- (in game, 2026-12-20). Lock values as in earlier games (2, 3, 4, 7, 10 = locked): a guess
    -- here, so the value is logged.
    if place.hide and locked then
        return nil, "this vehicle is locked (status " .. tostring(lock) .. ")"
    end
    local out = if place.sign > 0 then 0.6 else -0.6
    if not place.hide then
        -- Behind a bed: the mod lowers a raised tailgate for the load and raises it after. Over a
        -- gate that is already down the game's own CLOSE line took the button (seen in
        -- game), so there the line sits out past the gate's edge, nearer the player: a try.
        local down = gate_down(veh)
        local hinge = place.ahead + place.sign * BED_IN
        return { veh = veh, right = 0.0, ahead = place.ahead, up = place.up, front = place.sign > 0, hide = false,
            lower = not down, key = if down then "gate down" else "gate up",
            pr = 0.0, pa = if down then hinge + place.sign * 0.9 else place.ahead + out, pu = place.up + (if down then 0.3 else 0.4) }, nil
    end
    return { veh = veh, right = 0.0, ahead = place.ahead, up = place.up, front = place.sign > 0, hide = place.hide,
        key = "trunk", pr = 0.0, pa = place.ahead + out, pu = place.up + 0.4 }, nil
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
-- and a cooler loaded at the back sat through the engine cover (seen in game). This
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
-- The hand on a rear door: the game's own door pull from getting into a car (clip `door_open`,
-- 1.00 s; clip data read 2026-12-20, FIRST TRY). There is no clip for closing one from outside.
M.DOOR_OPEN_FOR, M.DOOR_SWING_AT = 1.0, 0.45
local DOOR_PULL = false   -- both pulls tried looked wrong in game (2026-12-20)
function M.door_clip(spot: Spot): string?
    if not spot.seat or not DOOR_PULL then return nil end
    -- The rear `narrow_door` pull is a sidestep in a tight gap (the character
    -- dodges aside); the rear doors have no other. The front doors' plain `door_open` (1.00 s) is used.
    return "gameplay@vehicles@car@enter@standard@default@front_" .. (if spot.seat == 1 then "left" else "right") .. "@normal"
end
function M.seat_door(spot: Spot, open: boolean)
    if not spot.seat then return end
    if open then
        call("VEHICLE::SET_VEHICLE_DOOR_OPEN", "h,i32,b,b->", spot.veh, spot.seat, false, false)
    else
        call("VEHICLE::SET_VEHICLE_DOOR_SHUT", "h,i32,b->", spot.veh, spot.seat, false)
        vise.log(string.format("[reel] research: rear door %d asked to shut, open by %s", spot.seat,
            tostring(call("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO", "h,i32->f32", spot.veh, spot.seat))))
    end
end

-- `hand`: a rear door is left for the hand to open (M.seat_door at M.DOOR_SWING_AT).
function M.trunk_lid(spot: Spot, open: boolean, ped: string?, hand: boolean?)
    if spot.seat and not (open and hand) then M.seat_door(spot, open) end
    if spot.seat then return end   -- the player is placed and turned by side_step
    if spot.side then
        -- over the side of a bed there is nothing to open; the player is turned square to the vehicle
        if ped then
            local right = stands(ped, spot.veh)
            local vh = call("ENTITY::GET_ENTITY_HEADING", "h->f32", spot.veh)
            if spot.aft and type(vh) == "number" then
                call("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, vh)
            elseif right and type(vh) == "number" then
                call("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, vh + (if right > 0 then math.pi / 2 else -math.pi / 2))
            end
        end
        return
    end
    if spot.hide == false and not spot.lower then
        -- a tailgate that was already down stays down
    elseif open then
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
    local heading: number? = if type(vh) == "number" then (if spot.front then vh + math.pi else vh) else nil
    local up = spot.up
    if spot.side and entity and type(vy) == "number" then
        -- over the side: it stays where the hand has brought it (it jumped to the set spot
        -- before, seen in game 2026-12-20), kept off the bed's walls
        local cx, cy = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", entity, true)
        if type(cx) == "number" and type(cy) == "number" then
            local dx, dy = cx - vx, cy - vy
            if spot.deck then
                spot.right = spot.right + math.clamp(dx * fy - dy * fx - spot.right, -0.3, 0.3)
            else
                spot.right = math.clamp(dx * fy - dy * fx, -0.35, 0.35)
            end
            spot.ahead = spot.ahead + math.clamp(dx * fx + dy * fy - spot.ahead, -0.3, 0.3)
            -- and clear of the tailgate: it came to rest up on the gate's top edge (screenshot)
            local place = M.trunk_place(spot.veh)
            if place then
                local hinge = place.ahead + place.sign * BED_IN
                local along = math.clamp((hinge - spot.ahead) * place.sign, 0.65, 1.5)
                spot.ahead = hinge - place.sign * along
            end
            x = vx + spot.right * fy + spot.ahead * fx
            y = vy - spot.right * fx + spot.ahead * fy
        end
        -- and it keeps the facing it has in the hand: the turn to the truck's own facing was
        -- the jarring part (in game, 2026-12-20)
        local ch = call("ENTITY::GET_ENTITY_HEADING", "h->f32", entity)
        if type(ch) == "number" and type(vh) == "number" then
            spot.turn = ch - vh
            heading = ch
        end
    end
    if not spot.hide and not spot.seat and type(vz) == "number" then
        -- an open bed: on top of whatever is already lying there (in game, 2026-12-20: it sat in
        -- the middle of the bed's clutter). A ray straight down on the spot; mask 19 = map,
        -- vehicles and objects as in earlier games (a guess), the carried cooler left out.
        -- Five rays, under the middle and the four corners of the cooler. Where they agree the
        -- place is flat. On one ray it came to rest tilted on a wheel arch; on the highest of
        -- five it hung in the air with one corner over the arch (seen in game). So the
        -- place is moved toward the middle of the bed until it is flat; failing that the
        -- flattest place tried, on its highest point.
        local function probe(r: number, a: number): (number?, number?)
            local lo: number?, hi: number? = nil, nil
            for _, o in { { 0.0, 0.0 }, { 0.22, 0.15 }, { -0.22, 0.15 }, { 0.22, -0.15 }, { -0.22, -0.15 } } do
                local rx, ry = vx + (r + o[1]) * fy + (a + o[2]) * fx, vy - (r + o[1]) * fx + (a + o[2]) * fy
                local okr, ray = pcall(vise.native.call, "SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE",
                    "v3,v3,i32,h,i32->i32", rx, ry, vz + up + 1.2, rx, ry, vz + up - 0.3, 19, entity or NO_ONE, 7)
                if okr and type(ray) == "number" then
                    local hit, at, normal, ent = buffer.create(16), buffer.create(32), buffer.create(32), buffer.create(32)
                    pcall(vise.native.call, "SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", ray, hit, at, normal, ent, false)
                    local top = buffer.readf32(at, 8)
                    if buffer.readu32(hit, 0) ~= 0 and top == top and top > vz + up - 0.3 and top < vz + up + 1.2 then
                        if not lo or top < lo then lo = top end
                        if not hi or top > hi then hi = top end
                    end
                end
            end
            return lo, hi
        end
        local r0, a0 = spot.right, spot.ahead
        local inward = if spot.front then -0.3 else 0.3   -- further into the bed, away from the tailgate
        local best: { r: number, a: number, hi: number, spread: number }? = nil
        -- Of the flat places the LOWEST wins (the floor, not the top of a rail, a gate or a box
        -- that happens to be level); the asked place wins a tie.
        for _, c in { { r0, a0 }, { r0 * 0.5, a0 }, { 0.0, a0 }, { 0.0, a0 + inward }, { r0 * 0.5, a0 + inward }, { 0.0, a0 + 2 * inward } } do
            local lo, hi = probe(c[1], c[2])
            if lo and hi then
                local spread = hi - lo
                local flat, best_flat = spread < 0.05, best ~= nil and best.spread < 0.05
                if not best or (flat and (not best_flat or hi < best.hi - 0.05)) or (not flat and not best_flat and spread < best.spread) then
                    best = { r = c[1], a = c[2], hi = hi, spread = spread }
                end
            end
        end
        if best then
            vise.log(string.format("[reel] research: bed surface at right %.2f ahead %.2f (asked %.2f %.2f), height %.2f, uneven by %.2f",
                best.r, best.a, r0, a0, best.hi - vz, best.spread))
            spot.right, spot.ahead = best.r, best.a
            x, y = vx + best.r * fy + best.a * fx, vy - best.r * fx + best.a * fy
            up = best.hi - vz + 0.02
        else
            vise.log("[reel] research: bed surface: no ray hit")
        end
        spot.up = up
    end
    -- for a lidded trunk the new cooler is made out of sight below the car, and only shows
    -- up fastened and hidden (it was seen low for a moment before it vanished)
    if not M.place_at(x, y, vz + up - (if spot.hide then UNSEEN_BELOW else 0.0), heading) then return false end
    load = spot
    return true
end

function M.loaded(): boolean
    return load ~= nil
end

-- True once, when the vehicle the cooler belongs in is no longer in the world (the game took
-- it away, or it was destroyed and cleared). The cooler then belongs in no vehicle.
function M.vehicle_gone(): boolean
    local l = load
    if not l then return false end
    if valid(l.veh) and call("ENTITY::DOES_ENTITY_EXIST", "h->b", l.veh) ~= false then return false end
    load, fastened = nil, nil
    return true
end

-- The cooler belongs in this vehicle from now on, with no motion played: where a load from
-- behind would put it (the middle of the trunk or of the bed). For after a restart of the
-- game (game/cooler_home). Nothing is made here: M.reload_loaded makes the cooler when the
-- player is near. False and why when a cooler is in the world or the vehicle takes none.
function M.load_into(veh: string): (boolean, string)
    if entity or asked then return false, "a cooler is in the world" end
    local place, why = M.trunk_place(veh)
    if not place then return false, why end
    load = { veh = veh, right = 0.0, ahead = place.ahead, up = place.up, hide = place.hide, front = place.sign > 0 } :: any
    return true, why
end

-- For the save: which vehicle holds the cooler and where in it, as one text (nil when none).
-- A reload of the mod forgot the vehicle and the cooler went back to where it last stood on
-- the ground (in game, 2026-12-20). The vehicle is named by its handle and model; after the
-- game itself has been restarted the handle names nothing (or something else), which the
-- model check and "is a vehicle" are there to catch.
function M.load_record(): string?
    local l = load :: any
    if not l then return nil end
    local hex: { string } = {}
    for i = 1, #l.veh do table.insert(hex, string.format("%02X", string.byte(l.veh, i))) end
    return table.concat({ table.concat(hex), tostring(call("ENTITY::GET_ENTITY_MODEL", "h->u64", l.veh)),
        string.format("%.3f", l.right), string.format("%.3f", l.ahead), string.format("%.3f", l.up),
        string.format("%.3f", l.turn or (if l.front then math.pi else 0.0)),
        if l.hide then "1" else "0", tostring(l.seat or -1), if l.front then "1" else "0" }, ",")
end

-- Takes a saved record back. True when that vehicle is still there.
function M.restore_load(record: string): boolean
    local f = string.split(record, ",")
    if #f < 9 or #f[1] % 2 ~= 0 or #f[1] == 0 then return false end
    local bytes: { string } = {}
    for i = 1, #f[1], 2 do
        local n = tonumber(string.sub(f[1], i, i + 1), 16)
        if not n then return false end
        table.insert(bytes, string.char(n))
    end
    local veh = table.concat(bytes)
    local right, ahead, up, turn = tonumber(f[3]), tonumber(f[4]), tonumber(f[5]), tonumber(f[6])
    if not (right and ahead and up and turn) then return false end
    if not valid(veh) or call("ENTITY::DOES_ENTITY_EXIST", "h->b", veh) ~= true
        or call("ENTITY::IS_ENTITY_A_VEHICLE", "h->b", veh) ~= true then return false end
    if tostring(call("ENTITY::GET_ENTITY_MODEL", "h->u64", veh)) ~= f[2] then return false end
    local seat = tonumber(f[8])
    load = { veh = veh, right = right, ahead = ahead, up = up, turn = turn, hide = f[7] == "1",
        seat = if seat and seat >= 0 then seat else nil, front = f[9] == "1" } :: any
    return true
end

-- A cooler that belongs in a vehicle and is not in the world is made again at that vehicle
-- (out of sight below it for a lidded trunk) and fastened when it turns up. `near` = the
-- player's place and how close they must be. Nil when there is nothing to do.
function M.reload_loaded(px: number, py: number, within: number): boolean?
    local l = load
    if not l or entity or asked then return nil end
    if not valid(l.veh) or call("ENTITY::DOES_ENTITY_EXIST", "h->b", l.veh) == false then
        load = nil
        return false
    end
    local vx, vy, vz = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", l.veh, true)
    if type(vx) ~= "number" or type(vy) ~= "number" or type(vz) ~= "number" then return nil end
    if (vx - px) ^ 2 + (vy - py) ^ 2 > within ^ 2 then return nil end
    local keep = l
    local ok = M.place_at(vx, vy, vz + l.up - (if (l :: any).hide then UNSEEN_BELOW else 0.0), nil)
    load = keep
    return ok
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
    -- No VEHICLE::GET_CLOSEST_VEHICLE here: it crashed the game on a fresh launch (see behind()).
    local ok: boolean, veh: any = false, nil
    local why: string? = nil
    local touching: any = nil
    -- What it stands on, by a ray straight down (vehicles only): a boat on a trailer drove off
    -- from under the map icon (in game, 2026-12-20), and the search above finds only the
    -- player's own car. FIRST TRY.
    local on_top = false
    local okr, ray = pcall(vise.native.call, "SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE",
        "v3,v3,i32,h,i32->i32", x, y, z + 0.3, x, y, z - 0.6, 2, h, 7)
    if okr and type(ray) == "number" then
        local hit, at, normal, ent = buffer.create(16), buffer.create(32), buffer.create(32), buffer.create(32)
        pcall(vise.native.call, "SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", ray, hit, at, normal, ent, false)
        local under = buffer.readstring(ent, 0, 16)
        if buffer.readu32(hit, 0) ~= 0 and valid(under) and call("ENTITY::IS_ENTITY_A_VEHICLE", "h->b", under) == true then
            ok, veh, on_top = true, under, true
        end
    end
    if on_top then
        -- nothing more to ask
    elseif not ok or not valid(veh) then
        why = "no vehicle under it"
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
    -- A cooler standing on the ground against a car is not on it (it was fastened under a
    -- lowered tailgate, seen in game 2026-12-20): on a car it must sit up on something.
    local vmodel = call("ENTITY::GET_ENTITY_MODEL", "h->u64", veh)   -- one value: call() gives back more
    if not on_top and dz < 0.2 and call("VEHICLE::IS_THIS_MODEL_A_CAR", "u64->b", vmodel) == true then
        local said = string.format("it stands on the ground beside a car (up %.2f)", dz)
        if said ~= fasten_said then
            fasten_said = said
            return "cooler not fastened: " .. said
        end
        return nil
    end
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

-- The game's own motions for a truck bed (clip data read 2026-12-20; none seen in game yet):
-- a box over a lowered tailgate, and a bag swung over the side of a pickup (there is no box
-- version of that one). Grab and set-down times are guesses.
local VS = "gameplay@interaction_prop@veh_storage@"
local GATE_STOW, GATE_LIFT = VS .. "storage@tg_down_90cm@med_box_no_handles@stow@stand@lh", VS .. "storage@tg_down_90cm@med_box_no_handles@remove@stand@lh"
-- A back seat: the box clips for an open space 60 cm up, with no lid to lift. The sedan
-- "quick stow" set tried first is a TRUNK motion.
local SEAT_STOW, SEAT_LIFT = VS .. "storage@no_tg_60cm@med_box_no_handles@stow@stand@lh", VS .. "storage@no_tg_60cm@med_box_no_handles@remove@stand@lh"
local SIDE_STOW, SIDE_LIFT = VS .. "quick_stow@pickup_classic@side@duffle_bag@stow@lh", VS .. "quick_stow@pickup_classic@side@duffle_bag@remove@lh"

-- Beside a bed the player is moved to a set distance from the bed's wall before the motion:
-- from anywhere else the cooler went through the wall (in game, 2026-12-20). The distance and
-- the moment the cooler leaves the hand are tuned in game with test keys (M.tune).
local side_stand, side_release, side_grab = 0.45, 2.0, 1.3
local SEAT_OUT, SEAT_AFT = 0.45, 0.6   -- from the body's side, and back of the cooler's place on the seat (guesses)
local sliding: { ped: string, fx: number, fy: number, tx: number, ty: number, z: number, t: number }? = nil
local SLIDE_FOR = 0.3

-- Starts the step to the standing spot beside the bed; false when there is none to take.
function M.side_step(ped: string, spot: Spot): boolean
    if (not spot.side and not spot.seat) or spot.aft then return false end
    local right = stands(ped, spot.veh)
    local half = half_width(spot.veh)
    if not right or not half then return false end
    local px, py, pz = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    local vx, vy = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", spot.veh, true)
    local fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", spot.veh)
    if type(px) ~= "number" or type(vx) ~= "number" or type(fx) ~= "number" then return false end
    local r = (if right > 0 then 1 else -1) * (half + (if spot.seat then SEAT_STAND else side_stand))
    local a = if spot.seat then spot.ahead - SEAT_BACK else spot.ahead
    if spot.seat then
        -- At the rear edge of the door opening, close to the body, turned toward the seat: out of
        -- the door's swing (it is hinged ahead of the seat). Standing level with the seat the
        -- opening door pushed the player round and the reach went through it (in game, 2026-12-20).
        local bx = bone_at(spot.veh, if spot.seat == 1 then "door_dside_r" else "door_pside_r")
        local body = if bx and math.abs(bx) > 0.4 and math.abs(bx) < half then math.abs(bx) else half - 0.25
        r = (if right > 0 then 1 else -1) * (body + SEAT_OUT)
        a = spot.ahead - SEAT_AFT
    end
    local tx, ty = vx + r * fy + a * fx, vy - r * fx + a * fy
    sliding = { ped = ped, fx = px, fy = py, tx = tx, ty = ty, z = pz, t = 0.0 }
    if spot.seat then
        -- A seat well above the knee takes the waist-high reach (the 60 cm one bent to the cab
        -- floor of a pickup while the cooler was on the seat: seen in game 2026-12-20).
        local _, _, vz = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", spot.veh, true)
        if type(vz) == "number" and type(pz) == "number" then
            local above = vz + spot.up - (pz - FEET)
            spot.high = above > SEAT_HIGH
            vise.log(string.format("[reel] research: back seat place %.2f above the feet, %s reach", above, if spot.high then "waist-high" else "knee-high"))
        end
        local sx, sy = vx + spot.right * fy + spot.ahead * fx, vy - spot.right * fx + spot.ahead * fy
        call("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, math.atan2(-(sx - tx), sy - ty))
    end
    vise.log(string.format("[reel] beside the %s: step to %.2f m from the centre line (half width %.2f, was %.2f)",
        if spot.seat then "rear door" else "bed", math.abs(r), half, math.abs(right)))
    return true
end

-- The motion that puts the cooler in at this spot: clip set, seconds of its rf_enter, when the
-- cooler leaves the hand, when it is over.
function M.stow_clip(spot: Spot): (string, number, number, number)
    if spot.seat and spot.high then return GATE_STOW, 0.83, 2.2, 4.2 end
    if spot.seat then return SEAT_STOW, 0.70, 1.6, 3.0 end
    if spot.side then return SIDE_STOW, 0.83, side_release, math.max(4.6, side_release + 1.0) end
    if spot.hide == false then return GATE_STOW, 0.83, 2.2, 4.2 end
    return VS .. "storage@no_tg_60cm@med_box_no_handles@stow@stand@lh", 0.70, 1.6, 3.0
end

local function lift_enter_for(): number
    local ft = from_trunk
    if not ft then return LIFT_ENTER_FOR end
    if ft.seat and not ft.high then return 0.67 end
    if ft.side or ft.hide == false then return 0.90 end
    return TRUNK_ENTER_FOR
end

local function lift(): (string, number)
    local ft = from_trunk
    if ft and ft.seat and ft.high then return GATE_LIFT, 1.7 end
    if ft and ft.seat then return SEAT_LIFT, 1.6 end
    if ft and ft.side then return SIDE_LIFT, side_grab end
    if ft and ft.hide == false then return GATE_LIFT, 1.7 end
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
-- walking hand on the handle would hang the cooler below the arm there (in game,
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
    if not h or carried or not ready or handing or door_first then return false end
    -- in a trunk it stays fastened (and hidden) until the hand takes it; the lid opens first
    from_trunk = if load and load.hide ~= nil and fastened then load else nil
    if from_trunk and from_trunk.seat then
        M.side_step(ped, from_trunk)
        vise.log("[reel] cooler off a back seat, door " .. tostring(from_trunk.seat))
    elseif from_trunk and from_trunk.hide == false then
        -- out of a bed: from behind over the tailgate (lowered for it if up), else over the side
        local right, ahead = stands(ped, from_trunk.veh)
        -- behind = out past the tailgate's hinge; beside the bed a player also stands within
        -- LOAD_ASIDE of the centre line (in game 2026-12-20: the gate moved for a side take-out)
        local place = M.trunk_place(from_trunk.veh)
        local at_end = false
        if right ~= nil and ahead ~= nil and place then
            local along = (place.ahead + place.sign * BED_IN - ahead) * place.sign
            at_end = along < -0.2 and math.abs(right) <= LOAD_ASIDE
        end
        from_trunk.side = not at_end
        from_trunk.lower = at_end and not gate_down(from_trunk.veh)
        if not place then
            -- a deck with no tailgate: from behind it the player faces along the truck
            local half = half_width(from_trunk.veh)
            from_trunk.aft = right ~= nil and half ~= nil and math.abs(right) < half
        end
        if from_trunk.side then M.side_step(ped, from_trunk) end
        vise.log("[reel] cooler out of a bed: " .. (if at_end then (if from_trunk.lower then "over the tailgate, lowered for it" else "over the lowered tailgate") else "over the side"))
    end
    if from_trunk then M.trunk_lid(from_trunk, true, ped, true) else M.unfasten() end
    -- Picked up within the two seconds after a put-down, the swap took the cooler out of the
    -- hand in mid lift and left a new one (and the map icon) on the ground (log, 2026-12-20).
    resting = nil
    call("ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,i32,b->", h, 0, true)
    call("TASK::TASK_CARRIABLE", "h,u32,h,i32,i32->", h, STYLE, NO_ONE, 0, 0)
    if Guard.off("TASK::TASK_CARRIABLE") then return false end
    local dc = if from_trunk then M.door_clip(from_trunk) else nil
    if from_trunk and from_trunk.seat and not dc then
        -- no hand pull: the door swings once the player has stepped clear of it
        door_first = { t = -0.35, swung = false, dict = "", playing = true }
        lift_base = false
        return true
    end
    if dc then
        -- the hand opens the rear door first; the lift starts when that is over (tick)
        -- (after the step to the standing spot: started during it, the pull was not seen)
        door_first = { t = -0.35, swung = false, dict = dc, playing = false }
        lift_base = false
        return true
    end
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
                -- Not something that can be stolen: picking it up out of a vehicle has brought a
                -- theft report (in game, 2026-12-20). Argument shapes read from the game. FIRST TRY.
                pcall(vise.native.call, "OBJECT::_SET_OBJECT_CAN_BE_STOLEN", "h,b->", h, false)
                fastened = nil
                handing, resting, door_first = nil, nil, nil
                if a.heading then call("ENTITY::SET_ENTITY_HEADING", "h,f32->", h, a.heading) end
                -- A new cooler hangs where it was made until something touches it (seen in
                -- game 2026-12-20, a hand's width above the ground): a push down wakes it.
                if load then
                    apply_load()
                else
                    call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", h, 0.0, 0.0, -1.0)
                    watch = { x = a.x, y = a.y, z = a.z, t = 4.0 }
                end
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
    local sl = sliding
    if sl then
        sl.t += dt
        local k = math.min(sl.t / SLIDE_FOR, 1.0)
        call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", sl.ped, sl.fx + (sl.tx - sl.fx) * k, sl.fy + (sl.ty - sl.fy) * k, sl.z, false, false, false, 0.0)
        if k >= 1.0 then sliding = nil end
    end
    local w = watch
    if h and w then
        w.t -= dt
        if carried or fastened or w.t <= 0 then
            watch = nil
        else
            local _, _, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
            if type(z) == "number" and z < w.z - 0.5 then
                watch = nil
                call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", h, w.x, w.y, w.z + 0.05, false, false, false, 0.0)
                call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", h, 0.0, 0.0, 0.0)
                vise.log(string.format("[reel] cooler fell through the ground (%.2f below where it was made): put back", w.z - z))
            end
        end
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
        local df = door_first
        if df then
            df.t += dt
            if not df.playing and df.t >= 0 then
                df.playing = true
                Guard.try("anim.play", vise.anim.play, ped, df.dict, "door_open", { blend_in = 0.2, blend_out = 0.2, auto_request = true })
            end
            if not df.swung and df.t >= (if df.dict == "" then 0.0 else M.DOOR_SWING_AT) then
                df.swung = true
                if from_trunk then M.seat_door(from_trunk, true) end
            end
            if df.t >= (if df.dict == "" then 0.35 else M.DOOR_OPEN_FOR) then
                door_first = nil
                handing = 0.0
                Guard.try("anim.play", vise.anim.play, ped, (lift()), LIFT_ENTER, { blend_in = 0.2, blend_out = 0.0, auto_request = true })
            end
        end
        local hd = handing
        if hd then
            hd += dt
            handing = hd
            if not lift_base and hd >= lift_enter_for() then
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
