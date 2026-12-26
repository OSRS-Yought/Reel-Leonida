-- reel_leonida/game/cooler_take: taking a fish out of the cooler, as the game takes a drink.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- The motion is the game's own reach into a cooler (the left-hand one, with its ice
-- rattle): one clip for the person and one for the cooler's lid, written for
-- prop_am_coolbox_02a/02b. Read from the clip data (2026-12-19): the person stands in
-- FRONT of the cooler, facing it, about half a metre from its middle; the lid is open from
-- 0.43 s, the left hand is down in the cooler from 0.4 to 0.8 s and out by 1.0 s, the lid
-- shuts by 1.53 s. After that the clip lifts a drink to the mouth, so it is stopped there.
--
-- This file only walks the person there and plays the motion. It says when the hand is in
-- the cooler ("reach"); the caller puts the fish in the hand then (game/fish_hand).
--
-- Not yet seen in game: the standing spot, and whether the hand-over plays well over the clip.

local Guard = require("reel_leonida/game/guard")

local M = {}

local DICT = "gameplay@interaction_prop@ambient@cooler@cooler_beer_02@stand@front@lh@ground"
local CLIP_PERSON, CLIP_COOLER = "rf_base", "rf_base_coolbox"
local FRONT = 0.52                    -- metres in front of the cooler's middle
local REACH = 4.0                     -- no walking to a cooler further away than this
local NEAR = 0.12                     -- close enough to the spot to settle on it
local WALK_FOR = 5.0                  -- seconds of walking before settling anyway
-- A walk of a step or two often never starts (the game's go-to does nothing that near),
-- which left the character standing the whole five seconds (in game 2026-12-19). Standing
-- still this long on the way counts as arrived.
local STILL_FOR, STILL_STEP = 0.4, 0.02
local FACING = 0.7                    -- cosine: the cooler is left as it stands within about 45 degrees
local SNAP = 1.0                      -- never moved onto the spot from further away than this
local HAND_IN = 0.8                   -- the hand is at its lowest in the cooler
local STOP_AT = 1.6                   -- lid shut; before the drink is lifted
local NO_ONE = string.rep("\0", 16)
local BLEND = { blend_in = 0.25, blend_out = 0.3, auto_request = true }

local call = Guard.call

type Run = {
    ped: string, cooler: string,
    x: number, y: number, z: number, heading: number,
    t: number, playing: boolean, reached: boolean,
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
    return bx + fx * FRONT, by + fy * FRONT, math.atan2(fx, -fy)
end

function M.busy(): boolean
    return run ~= nil
end

-- Starts the walk to `cooler`. False when it is out of reach or cannot be read, or a
-- take-out is already running.
function M.begin(ped: string, cooler: string, stay: boolean?): boolean
    if run or not (valid(ped) and valid(cooler)) then return false end
    local px, py, pz = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    local bx, by = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", cooler, true)
    local fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", cooler)
    if type(px) ~= "number" or type(bx) ~= "number" or type(fx) ~= "number" then return false end
    if math.sqrt((bx - px) ^ 2 + (by - py) ^ 2) > REACH then return false end
    -- The standing spot is on one side of the cooler (its front), and that side can be
    -- off a pier's edge or against a wall: the walk then took the character round the
    -- cooler and into the water (in game 2026-12-19). The player's own side is ground
    -- they can stand on, so a cooler that shows them another side is turned to them.
    local dx, dy = (px - bx) * 1, (py - by) * 1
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
    run = { ped = ped, cooler = cooler, x = sx, y = sy, z = pz, heading = heading,
        lx = px, ly = py, still = 0.0, t = 0.0, playing = false, reached = false }
    return true
end

function M.cancel()
    local r = run
    if r and not r.playing then call("TASK::CLEAR_PED_TASKS", "h,b->", r.ped, true) end
    run = nil
end

-- Call every tick. Returns "reach" on the tick the hand is down in the cooler, "done" when
-- the motion has been ended, "failed" when the cooler vanished on the way, else nil.
function M.tick(dt: number): string?
    local r = run
    if not r then return nil end
    r.t += dt
    if not r.playing then
        if call("ENTITY::DOES_ENTITY_EXIST", "h->b", r.cooler) == false then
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
        Guard.try("anim.play", vise.anim.play, r.ped, DICT, CLIP_PERSON, BLEND)
        Guard.try("anim.play", vise.anim.play, r.cooler, DICT, CLIP_COOLER, BLEND)
        r.playing, r.t = true, 0.0
        return nil
    end
    if not r.reached and r.t >= HAND_IN then
        r.reached = true
        return "reach"
    end
    if r.t >= STOP_AT then
        Guard.try("anim.stop", vise.anim.stop, r.ped, DICT, CLIP_PERSON, 0.3)
        run = nil
        return "done"
    end
    return nil
end

return M
