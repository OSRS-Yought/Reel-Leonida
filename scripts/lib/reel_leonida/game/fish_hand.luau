-- reel_leonida/game/fish_hand: a kept fish as a thing in the player's hand.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- The fish is a real dead fish carried the game's own way, so the game draws its own THROW
-- and DROP, names the fish, and a trunk offers to stow it. Three things make that happen
-- (research/fish-carry-pick, tried in game 2026-12-19):
--   * the carrying flags a dead iguana has (data/carry FLAGS) make a dead fish a carriable
--     animal to the game;
--   * the game's carry table has no fish, so the fish-carry plugin answers for this fish's
--     model with the carry data/carry picks for its size and build, shifted and turned as
--     fitted;
--   * the game's own hand-over task then puts it in the hand, with no PICK UP press.
--
-- The fish is a new fish of the same kind: the one from the catch is removed by the keep.
-- Which fish it is (weight, where caught) is the caller's business.
--
-- Not here yet: the tail sway of a carried fish (still in the research script).

local Guard = require("reel_leonida/game/guard")
local Carry = require("reel_leonida/data/carry")
local NpcDirector = require("npc_director")

local M = {}

local EV_SET = "reel_leonida.fish_carry.set"
local EV_POSE = "reel_leonida.fish_carry.pose"
-- Seconds after the fish appears. These are the values the hand-over was seen working
-- with; none has been tried shorter.
local KILL_AT = 1.0        -- a live fish cannot be carried
local FIT_AT = 3.0         -- dead and settled: measure it and tell the plugin its carry
local HAND_AT = 4.0        -- the plugin's answer is in place: hand it over
local SHOW_AFTER = 0.4     -- after the hand-over, so it is not seen flying to the hand
local CARRY_SETTLE = 1.5   -- seconds after a hand-over before "not carrying" counts
local SPAWN_WAIT = 10.0
local BEHIND = 0.6         -- metres behind the player, where the new fish waits unseen
local BONES_TO, BONE_GAP = 120, 8

local call = Guard.call

local director: any = nil
local fish: string? = nil
local model_id = ""
local stage = "none"                   -- none, coming, hand, ground
local stage_for = 0.0
local age = 0.0                        -- seconds since the fish appeared
local killed, fitted, shown = false, false, false
local picked: Carry.Pick? = nil
local serial = 0                       -- a fish that turns up for an older request is removed

local function valid(h: any): boolean
    return type(h) == "string" and vise.native.handle_valid(h)
end

local function delete(h: string?)
    if h and valid(h) then call("ENTITY::DELETE_ENTITY", "buf->", buffer.fromstring(h)) end
end

-- "none", "coming" (on its way to the hand), "hand" or "ground" (dropped or thrown).
function M.state(): string
    return stage
end

-- The fish itself, or nil.
function M.entity(): string?
    return fish
end

-- The carry it was given (data/carry), once measured.
function M.carry(): Carry.Pick?
    return picked
end

-- Where the fish is, or nil.
function M.pos(): (number?, number?, number?)
    local h = fish
    if not h then return nil, nil, nil end
    local x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
    if type(x) ~= "number" then return nil, nil, nil end
    return x, y, z
end

-- Forgets the fish without touching it: something else (the cooler store) removes it.
function M.release()
    serial += 1
    fish, stage, picked = nil, "none", nil
end

function M.remove()
    local f = fish
    M.release()
    delete(f)
end

-- Starts putting a fish of `model` (its ID as "0x..." text) into the player's hand. False
-- when the game would not take the request. Any fish already out is removed first.
function M.give(ped: string, model: string): boolean
    M.remove()
    if not director then
        local ok, d = pcall(function() return NpcDirector.Director.new({ default_cleanup_mode = "delete" }) end)
        if not ok or not d then return false end
        director = d
    end
    local x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    if type(x) ~= "number" then return false end
    local fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", ped)
    if type(fx) ~= "number" or type(fy) ~= "number" then fx, fy = 0, 1 end
    model_id = model
    stage, stage_for, age = "coming", 0.0, 0.0
    killed, fitted, shown, picked = false, false, false, nil
    local mine = serial
    local ok = pcall(function()
        director:spawn_async({ model = model, x = x - fx * BEHIND, y = y - fy * BEHIND, z = z, snap_ground = false,
            search_radius = 3.0, timeout_ms = 8000 },
            function(h: string?, _err: string?)
                if not h then return end
                if mine ~= serial then
                    delete(h)
                    return
                end
                fish, age = h, 0.0
                call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, false)
                for _, i in Carry.FLAGS do
                    call("ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,u64,b->", h, Carry.flag_mask(i), true)
                end
            end)
    end)
    if not ok then
        M.release()
        return false
    end
    return true
end

-- Measures the fish, picks its carry and tells the plugin.
local function fit(f: string, ped: string)
    local pts: { { number } } = {}
    local missing = 0
    for i = 0, BONES_TO do
        local x, y, z = call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", f, i)
        if type(x) == "number" and not (x == 0 and y == 0 and z == 0) then
            missing = 0
            table.insert(pts, { x, y, z })
        else
            missing += 1
            if missing >= BONE_GAP then break end
        end
    end
    local length, nose = Carry.measure(pts)
    local p = Carry.pick(model_id, length, nose)
    picked = p
    for _, msg in Carry.pose_messages(p.action, p.pose) do
        Guard.try("events.emit", vise.events.emit, EV_POSE, msg)
    end
    Guard.try("events.emit", vise.events.emit, EV_SET, string.format("%s 0x%08X", model_id, p.config))
    call("TASK::_REQUEST_CARRIABLE_CONFIG", "u32,h->", p.config, ped)
    vise.log(string.format("[reel] fish in hand: %.2f m, %s carry 0x%08X", length, p.kind, p.config))
end

-- Call every tick with the player. Returns "in_hand" when the fish reaches the hand (also
-- after the game's own pick-up), "let_go" when the player has dropped or thrown it, "lost"
-- when it never came or is gone from the world, else nil.
function M.tick(dt: number, ped: string?): string?
    if director then pcall(function() director:tick(dt) end) end
    if stage == "none" then return nil end
    stage_for += dt
    local f = fish
    if not f then
        if stage_for >= SPAWN_WAIT then
            M.release()
            return "lost"
        end
        return nil
    end
    if call("ENTITY::DOES_ENTITY_EXIST", "h->b", f) == false then
        M.release()
        return "lost"
    end
    if not ped then return nil end
    age += dt

    if stage == "coming" then
        if not killed and age >= KILL_AT then
            killed = true
            call("ENTITY::SET_ENTITY_HEALTH", "h,i32,u64,u64,b,b->", f, 0,
                "0x0000000000000000", "0x0000000000000000", false, false)
        end
        if not fitted and age >= FIT_AT then
            fitted = true
            fit(f, ped)
        end
        local p = picked
        if p and age >= HAND_AT then
            call("TASK::TASK_CARRIABLE", "h,u32,h,i32,i32->", f, p.config, ped, 0, 0)
            if Guard.off("TASK::TASK_CARRIABLE") then
                M.remove()
                return "lost"
            end
            stage, stage_for = "hand", 0.0
            return "in_hand"
        end
        return nil
    end

    if not shown and stage_for >= SHOW_AFTER then
        shown = true
        call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", f, true)
    end
    local carried = call("PED::_GET_FIRST_ENTITY_PED_IS_CARRYING", "h->h", ped)
    local mine = valid(carried) and carried == f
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
