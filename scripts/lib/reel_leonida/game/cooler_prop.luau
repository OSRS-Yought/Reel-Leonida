-- reel_leonida/game/cooler_prop: the cooler as an object in the world.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- The prop is the game's own player fish cooler. Tried in game 2026-12-18
-- (research/cooler-prop): VISE's create call queues the object and gives no handle, so it
-- is found again by model near the spot; a prompt on it shows on Y and reads; pinning it
-- to the player with collision off works as a carry; "set down" is remove and place anew.
--
-- What is in the cooler lives in inventory/cooler and the save. This file is only the box.

local Guard = require("reel_leonida/game/guard")

local M = {}

local MODEL = "prop_am_con_bag_player_fish_cooler_01a"
local FEET = 1.0                      -- the player's position is this far above the ground
local CARRY = { 0.33, 0.05, -0.62 }   -- where the carried cooler sits against the player
local FIND_EVERY, FIND_FOR = 0.25, 10.0
local ATTACH_SIG = "h,h,i32,v3,v3,b,b,b,b,i32->"

local call = Guard.call

local entity: string? = nil
local carried = false
local asked: { x: number, y: number, z: number, t: number, wait: number }? = nil

local function valid(h: any): boolean
    return type(h) == "string" and vise.native.handle_valid(h)
end

local function key(): string
    return vise.mm3_64(MODEL)
end

-- "none", "coming" (asked for, not there yet), "down" or "carried".
function M.state(): string
    if entity then return if carried then "carried" else "down" end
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
    if h then call("ENTITY::DELETE_ENTITY", "buf->", buffer.fromstring(h)) end
    entity, carried, asked = nil, false, nil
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

-- Pins the cooler to the player. False when there is no cooler down or the game refused.
function M.pick_up(ped: string): boolean
    local h = entity
    if not h or carried then return false end
    call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", h, false, false, false)
    call("ENTITY::ATTACH_ENTITY_TO_ENTITY", ATTACH_SIG, h, ped, -1, CARRY[1], CARRY[2], CARRY[3], 0, 0, 0,
        false, false, false, false, 2)
    if Guard.off("ENTITY::ATTACH_ENTITY_TO_ENTITY") then return false end
    carried = true
    return true
end

-- Call every tick. Returns "found" on the tick the asked-for cooler turns up, "lost" when
-- it never did or the one we had is gone from the world, else nil.
function M.tick(dt: number): string?
    local a = asked
    if a and not entity then
        a.t += dt
        a.wait -= dt
        if a.wait > 0 then return nil end
        a.wait = FIND_EVERY
        for _, mission in { true, false } do
            local ok, h = pcall(vise.native.call, "OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h",
                a.x, a.y, a.z, 3.0, key(), 0, mission)
            if ok and valid(h) then
                entity, asked, carried = h, nil, false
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
        entity, carried = nil, false
        return "lost"
    end
    return nil
end

return M
