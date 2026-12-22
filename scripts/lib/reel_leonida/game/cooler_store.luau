-- reel_leonida/game/cooler_store: putting a carried fish into the cooler, as the game does.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- The motion is the game's own: the fishing hangout's "keep fish" scene, one clip each for
-- the person, the fish, the cooler and the rod. Tried in game 2026-12-19
-- (research/fish-carry-pick) on prop_am_coolbox_02a/02b, the cooler the clips are written
-- for: the lid opens, the fish goes in, the lid closes, the rod is leaned aside and taken
-- up again.
--
-- What the clips do not do is place anyone. They are written around a scene in which the
-- cooler stands 0.72 m ahead and 0.12 m to the right of the person and faces the same way
-- (read from the clip data), so the person is walked to that spot behind the cooler first.
-- Standing anywhere else leaves the fish outside the cooler or knocks its lid off.
--
-- The scene has a rod in the right hand. A player holding a rod gets the whole scene, the
-- rod leaned aside and taken up again. A player whose rod is put away gets only the middle
-- of it (lid, fish, lid): no rod is taken out for the motion.

local Guard = require("reel_leonida/game/guard")

local M = {}

local DICT = "scripted@hang_outs@ho_par_keyco@ig12_keep_fish"
local CLIP_PERSON, CLIP_FISH, CLIP_COOLER, CLIP_ROD =
    "grab_pole_jason", "grab_pole_fish", "grab_pole_cooler_beer", "grab_pole_fishing_rod"
local AHEAD, RIGHT = 0.72, 0.12       -- where the cooler stands, seen from the person
local REACH = 4.0                     -- no walking to a cooler further away than this
local NEAR = 0.12                     -- close enough to the spot to settle on it
local WALK_FOR = 5.0                  -- seconds of walking before settling anyway
-- A walk of a step or two often never starts (the game's go-to does nothing that near),
-- which left the character standing the whole five seconds (in game 2026-12-19). Standing
-- still this long on the way counts as arrived.
local STILL_FOR, STILL_STEP = 0.4, 0.02
local FACING = 0.7                    -- cosine: the cooler is left as it stands within about 45 degrees
local SNAP = 1.0                      -- never moved onto the spot from further away than this
-- In the scene the lid is open from 1.0 s, the fish lies in the cooler from 1.4 s, the lid
-- is shut again at 2.05 s and the scene itself drops the fish out of sight at 2.7 s. The
-- fish is taken away in between, under the closed lid.
local FISH_GONE = 2.3
local LENGTH = 5.07
-- Everything after the lid is shut is the rod being taken up again, three seconds of it.
-- With a rod in hand, from TAIL_FROM on the person's and the rod's clips are started again
-- at that point of the scene and played faster, so the motion is the same and only brisker.
local TAIL_FROM, TAIL_RATE = 2.5, 1.8
-- Without a rod the scene is entered after the rod would have been leaned aside and left
-- once the lid is shut, blending back to standing. A rod taken out only for the motion
-- read as wrong at a cooler in a truck bed (in game, 2026-12-21). Both moments are
-- estimates from the lid times above; seen in game the same day, it reads as one motion.
local BARE_FROM, BARE_TO, BARE_OUT = 0.4, 2.45, 0.35
local NO_ONE = string.rep("\0", 16)
local BLEND = { blend_in = 0.25, blend_out = 0.25, auto_request = true }

local call = Guard.call

type Run = {
    ped: string, cooler: string, fish: string,
    x: number, y: number, z: number, heading: number,
    t: number, playing: boolean, gone: boolean,
    fast: boolean, ends: number, rod: boolean,
    lx: number, ly: number, still: number,   -- last place seen, and seconds without moving
}
local run: Run? = nil

local function valid(h: any): boolean
    return type(h) == "string" and vise.native.handle_valid(h)
end

-- Where to stand for a cooler at (bx, by) whose forward vector is (fx, fy), and the heading
-- to face (radians, zero along +y, growing counter-clockwise: the game's own measure).
function M.spot(bx: number, by: number, fx: number, fy: number): (number, number, number)
    local n = math.sqrt(fx * fx + fy * fy)
    if n < 1e-6 then fx, fy, n = 0, 1, 1 end
    fx, fy = fx / n, fy / n
    return bx - fx * AHEAD - fy * RIGHT, by - fy * AHEAD + fx * RIGHT, math.atan2(-fx, fy)
end

function M.busy(): boolean
    return run ~= nil
end

local function play(e: string, clip: string): boolean
    return Guard.try("anim.play", vise.anim.play, e, DICT, clip, BLEND) ~= nil
end

local function rod_entity(ped: string): string?
    local h = call("WEAPON::GET_CURRENT_PED_WEAPON_ENTITY_INDEX", "h,i32->h", ped, 0)
    return if valid(h) then h else nil
end

-- Starts storing `fish`, which `ped` is carrying, in `cooler`. False when the cooler is out
-- of reach or cannot be read, or a store is already running.
function M.begin(ped: string, cooler: string, fish: string, stay: boolean?): boolean
    if run or not (valid(ped) and valid(cooler) and valid(fish)) then return false end
    local px, py, pz = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    local bx, by = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", cooler, true)
    local fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", cooler)
    if type(px) ~= "number" or type(bx) ~= "number" or type(fx) ~= "number" then return false end
    if math.sqrt((bx - px) ^ 2 + (by - py) ^ 2) > REACH then return false end
    -- The standing spot is on one side of the cooler (its back), and that side can be
    -- off a pier's edge or against a wall: the walk then took the character round the
    -- cooler and into the water (in game 2026-12-19). The player's own side is ground
    -- they can stand on, so a cooler that shows them another side is turned to them.
    local dx, dy = (px - bx) * -1, (py - by) * -1
    local dn = math.sqrt(dx * dx + dy * dy)
    if dn > 0.3 and not stay then
        dx, dy = dx / dn, dy / dn
        local fn = math.sqrt(fx * fx + fy * fy)
        if fn < 1e-6 or (fx * dx + fy * dy) / fn < FACING then
            fx, fy = dx, dy
            call("ENTITY::SET_ENTITY_HEADING", "h,f32->", cooler, math.atan2(-fx, fy))
        end
    end
    local sx, sy, heading = M.spot(bx, by, fx, fy)
    if stay then
        -- A cooler in a vehicle: no walk to its standing spot (that spot can be inside a truck
        -- bed, and the settle put the character there; in game, 2026-12-20). The reach is played
        -- from where the player stands, facing the cooler.
        sx, sy, heading = px, py, math.atan2(-(bx - px), by - py)
    end
    if not stay then
        call("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,u64,u32,f32->",
            ped, sx, sy, pz, 1.0, NO_ONE, "0x0000000000000000", 786603, -1.0)
    end
    run = { ped = ped, cooler = cooler, fish = fish, x = sx, y = sy, z = pz, heading = heading,
        lx = px, ly = py, still = 0.0, t = 0.0, playing = false, gone = false,
        fast = false, ends = LENGTH, rod = rod_entity(ped) ~= nil }
    return true
end

-- Gives up a running store and leaves the fish where it is.
function M.cancel()
    local r = run
    if r and not r.playing then call("TASK::CLEAR_PED_TASKS", "h,b->", r.ped, true) end
    run = nil
end

-- Call every tick. Returns "stored" on the tick the fish has gone into the cooler (the
-- entity is removed here; the caller books it), "done" when the motion has ended, "failed"
-- when the fish or the cooler vanished on the way, else nil.
function M.tick(dt: number): string?
    local r = run
    if not r then return nil end
    r.t += dt
    if not r.playing then
        if call("ENTITY::DOES_ENTITY_EXIST", "h->b", r.fish) == false
            or call("ENTITY::DOES_ENTITY_EXIST", "h->b", r.cooler) == false then
            M.cancel()
            return "failed"
        end
        local px, py = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", r.ped, true)
        local d = if type(px) == "number" then math.sqrt((px - r.x) ^ 2 + (py - r.y) ^ 2) else math.huge
        if type(px) == "number" then
            if math.sqrt((px - r.lx) ^ 2 + (py - r.ly) ^ 2) > STILL_STEP then
                r.lx, r.ly, r.still = px, py, 0.0
            else
                r.still += dt
            end
        end
        if d > NEAR and r.t < WALK_FOR and r.still < STILL_FOR then return nil end
        call("TASK::CLEAR_PED_TASKS", "h,b->", r.ped, true)
        if d > SNAP then
            run = nil
            return "failed"
        end
        call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", r.ped, r.x, r.y, r.z, false, false, false, 0.0)
        call("ENTITY::SET_ENTITY_HEADING", "h,f32->", r.ped, r.heading)
        local rod = if r.rod then rod_entity(r.ped) else nil
        if rod then
            play(rod, CLIP_ROD)
            play(r.ped, CLIP_PERSON)
            play(r.fish, CLIP_FISH)
            play(r.cooler, CLIP_COOLER)
            r.playing, r.t = true, 0.0
            return nil
        end
        r.rod = false
        local from = { blend_in = 0.25, blend_out = BARE_OUT, auto_request = true,
            start_phase = BARE_FROM / LENGTH }
        for _, part in { { r.ped, CLIP_PERSON }, { r.fish, CLIP_FISH }, { r.cooler, CLIP_COOLER } } do
            Guard.try("anim.play", vise.anim.play, part[1], DICT, part[2], from)
        end
        r.playing, r.t, r.ends = true, BARE_FROM, BARE_TO
        return nil
    end
    if not r.gone and r.t >= FISH_GONE then
        r.gone = true
        -- a fish out of a trunk's storage is the game's until it is taken back
        call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", r.fish, true, true)
        call("ENTITY::DELETE_ENTITY", "buf->", buffer.fromstring(r.fish))
        return "stored"
    end
    if r.rod and not r.fast and r.t >= TAIL_FROM then
        r.fast = true
        local tail = { blend_in = 0.12, blend_out = 0.25, auto_request = true, rate = TAIL_RATE,
            start_phase = r.t / LENGTH }
        local quick = Guard.try("anim.play", vise.anim.play, r.ped, DICT, CLIP_PERSON, tail) ~= nil
        local rod = rod_entity(r.ped)
        if quick and rod then Guard.try("anim.play", vise.anim.play, rod, DICT, CLIP_ROD, tail) end
        if quick then r.ends = r.t + (LENGTH - r.t) / TAIL_RATE end
    end
    if r.t >= r.ends then
        if not r.rod then Guard.try("anim.stop", vise.anim.stop, r.ped, DICT, CLIP_PERSON, BARE_OUT) end
        run = nil
        return "done"
    end
    return nil
end

return M
