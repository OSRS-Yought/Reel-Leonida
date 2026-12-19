-- reel_leonida/game/fish_hand: a kept fish as a thing in the player's hand.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- The game's carry system refuses a fish, live or dead (research/fish-in-hand). It does
-- take a prop. So a tiny prop (a fishing hook, hidden) is carried the game's own way and
-- the fish is pinned to it. Tried in game 2026-12-18: with the one-hand side carry the
-- fish hangs nose up under the fist, the game draws its own THROW and PUT DOWN, and it
-- offers its own pick-up for a fish on the ground.
--
-- The fish is a new fish of the same kind: the one from the catch is removed by the keep.
-- It is left alive, because a dead one falls off the pin and a pinned corpse will not stay
-- (tried); one that comes loose is pinned again. It looks dead because it plays the game's
-- own clip for a dead fish held after unhooking. Which fish it is (weight, where caught) is the caller's business.

local Guard = require("reel_leonida/game/guard")
local NpcDirector = require("npc_director")

local M = {}

local GRIP = "prop_am_fishing_rod_hook_01a"
local STYLE = 0x54715E90               -- one hand at the side
local NO_ONE = string.rep("\0", 16)
local FEET = 1.0
local ATTACH_SIG = "h,h,i32,v3,v3,b,b,b,b,i32->"
-- The fish on the grip: offset in metres and turn in degrees (ATTACH_ENTITY_TO_ENTITY
-- reads its turn in radians). Found by the test's search in game: PLAIN stands a moving
-- fish nose up under the fist; POSED does the same for a fish playing its dead pose, whose
-- clip moves the skeleton inside the entity (measured by bones on the mackerel, nose 6 mm
-- from the hand bone, 2026-12-19; other species are assumed alike until seen).
local PLAIN = { 0.0, 0.0, 0.0, 90.0, 60.0, 40.0 }
local POSED = { -0.06, -0.06, 0.02, 180.0, 90.0, 40.0 }
-- The dead pose is a loop slowed twenty times: at full speed the fish drifts about.
local POSE_RATE = 0.05
local FIND_EVERY, FIND_FOR = 0.25, 10.0
local FISH_SETTLE = 0.5                -- seconds a new fish is left alone before the pin
local HAND_AFTER = 0.5                 -- seconds between "carriable" and the hand-over
local CARRY_SETTLE = 1.5               -- seconds after a hand-over before "not carrying" counts
local REPIN_EVERY = 0.5
local SHOW_AFTER = 0.4                 -- seconds after the hand-over before the fish is shown

local call = Guard.call

local director: any = nil
local grip: string? = nil
local fish: string? = nil
local asked: { x: number, y: number, z: number, t: number, wait: number }? = nil
local dead: { [string]: boolean } = {}
local stage = "none"                   -- none, coming, ready, hand, ground
local stage_for = 0.0
local fish_for = 0.0
local repin = 0.0
local pose_dict: string? = nil         -- the dead-pose clip dictionary, when the species has one
local pose_clip = "idle"
local shown = false                    -- the fish is hidden until it is in the hand
local serial = 0                       -- a fish that turns up for an older request is removed

local function valid(h: any): boolean
    return type(h) == "string" and vise.native.handle_valid(h)
end

local function delete(h: string?)
    if h and valid(h) then call("ENTITY::DELETE_ENTITY", "buf->", buffer.fromstring(h)) end
end

-- "none", "coming" (on its way to the hand), "hand" or "ground" (put down or thrown).
function M.state(): string
    return if stage == "ready" then "coming" else stage
end

-- Where the fish is, or nil.
function M.pos(): (number?, number?, number?)
    local h = grip
    if not h then return nil, nil, nil end
    local x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
    if type(x) ~= "number" then return nil, nil, nil end
    return x, y, z
end

function M.remove()
    serial += 1
    local g, f = grip, fish
    grip, fish, asked, stage = nil, nil, nil, "none"
    delete(f)
    if g then
        dead[g] = true
        delete(g)
    end
end

local function pin()
    local g, f = grip, fish
    if not g or not f then return end
    call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", f, false, false, false)
    local o = if pose_dict then POSED else PLAIN
    call("ENTITY::ATTACH_ENTITY_TO_ENTITY", ATTACH_SIG, f, g, -1, o[1], o[2], o[3],
        math.rad(o[4]), math.rad(o[5]), math.rad(o[6]), false, false, false, false, 2)
end

-- Starts the dead pose on the fish when it is not playing (it is asked for again until
-- the dictionary has loaded).
local function pose()
    local f, d = fish, pose_dict
    if not f or not d then return end
    if Guard.try("anim.is_playing", vise.anim.is_playing, f, d, pose_clip) == true then return end
    Guard.try("anim.play", vise.anim.play, f, d, pose_clip, { loop = true, rate = POSE_RATE, blend_in = 0, auto_request = true })
end

-- Starts putting a fish of `model` (its ID as "0x..." text) into the player's hand. False
-- when the game would not take the request. Any fish already out is removed first.
-- `dict` and `clip` name the species' dead pose (data/hold_pose); without them the fish
-- keeps moving in the hand.
function M.give(ped: string, model: string, dict: string?, clip: string?): boolean
    M.remove()
    pose_dict, pose_clip = dict, clip or "idle"
    if not director then
        local ok, d = pcall(function() return NpcDirector.Director.new({ default_cleanup_mode = "delete" }) end)
        if not ok or not d then return false end
        director = d
    end
    local x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    if type(x) ~= "number" then return false end
    local fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", ped)
    if type(fx) ~= "number" or type(fy) ~= "number" then fx, fy = 0, 1 end
    local px, py, pz = x - fx * 0.6, y - fy * 0.6, z - FEET
    call("TASK::_REQUEST_CARRIABLE_CONFIG", "u32,h->", STYLE, ped)
    if call("VISE::_CREATE_OBJECT", "u64,v3,b->i32", vise.mm3_64(GRIP), px, py, pz, true) ~= 1 then return false end
    asked = { x = px, y = py, z = pz, t = 0.0, wait = 0.0 }
    stage, stage_for, fish_for = "coming", 0.0, 0.0
    local mine = serial
    local ok = pcall(function()
        director:spawn_async({ model = model, x = px, y = py, z = z, snap_ground = false, search_radius = 3.0, timeout_ms = 8000 },
            function(h: string?, _err: string?)
                if not h then return end
                if mine ~= serial then
                    delete(h)
                    return
                end
                fish, fish_for, shown = h, 0.0, false
                -- not seen lying behind the player while it waits for the hand (2026-12-18)
                call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, false)
            end)
    end)
    if not ok then
        M.remove()
        return false
    end
    return true
end

local function find_grip(dt: number)
    local a = asked
    if not a or grip then return end
    a.wait -= dt
    if a.wait > 0 then return end
    a.wait = FIND_EVERY
    for _, mission in { true, false } do
        local ok, h = pcall(vise.native.call, "OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h",
            a.x, a.y, a.z, 3.0, vise.mm3_64(GRIP), 0, mission)
        if ok and valid(h) and not dead[h] then
            grip, asked = h, nil
            call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, false)
            return
        end
    end
end

-- Call every tick with the player. Returns "in_hand" when the fish reaches the hand (also
-- after the game's own pick-up), "let_go" when the player has put it down or thrown it,
-- "lost" when it never came or is gone from the world, else nil.
function M.tick(dt: number, ped: string?): string?
    if director then pcall(function() director:tick(dt) end) end
    if stage == "none" then return nil end
    stage_for += dt
    local g = grip
    if g and call("ENTITY::DOES_ENTITY_EXIST", "h->b", g) == false then
        grip = nil
        M.remove()
        return "lost"
    end
    if not ped then return nil end

    if stage == "coming" then
        find_grip(dt)
        if fish then fish_for += dt end
        if grip and fish and fish_for >= FISH_SETTLE then
            pin()
            pose()
            call("ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,i32,b->", grip, 0, true)
            call("TASK::TASK_CARRIABLE", "h,u32,h,i32,i32->", grip, STYLE, NO_ONE, 0, 0)
            stage, stage_for = "ready", 0.0
        elseif stage_for >= FIND_FOR then
            M.remove()
            return "lost"
        end
        return nil
    end
    if stage == "ready" then
        if stage_for < HAND_AFTER then return nil end
        call("ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,i32,b->", grip, 0x20000, true)
        call("TASK::TASK_CARRIABLE", "h,u32,h,i32,i32->", grip, STYLE, ped, 0, 0)
        if Guard.off("TASK::TASK_CARRIABLE") then
            M.remove()
            return "lost"
        end
        stage, stage_for = "hand", 0.0
        return "in_hand"
    end

    -- hand or ground: keep the fish on the grip, and watch who carries the grip
    if not shown and fish and stage_for >= SHOW_AFTER then
        shown = true
        call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", fish, true)
    end
    repin -= dt
    if repin <= 0 and fish then
        repin = REPIN_EVERY
        if call("ENTITY::IS_ENTITY_ATTACHED", "h->b", fish) == false then pin() end
        pose()
    end
    local carried = call("PED::_GET_FIRST_ENTITY_PED_IS_CARRYING", "h->h", ped)
    local mine = valid(carried) and carried == grip
    if stage == "hand" then
        if not mine and stage_for >= CARRY_SETTLE then
            stage, stage_for = "ground", 0.0
            return "let_go"
        end
    elseif mine then
        stage, stage_for = "hand", CARRY_SETTLE
        return "in_hand"
    end
    return nil
end

return M
