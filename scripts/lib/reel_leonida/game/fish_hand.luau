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
-- Several fish can be out at once (one in each hand, others on the ground): each is its
-- own object from M.new().
--
-- The carried fish's straightening and sway are in game/fish_sway.

local Guard = require("reel_leonida/game/guard")
local Carry = require("reel_leonida/data/carry")
local NpcDirector = require("npc_director")

local M = {}

local EV_SET = "reel_leonida.fish_carry.set"
local EV_POSE = "reel_leonida.fish_carry.pose"
-- Seconds after the fish appears. The hand-over was first seen working at 1 / 3 / 4 s
-- (2026-12-19), which Yought found slow; these are shorter and untried, so the hand-over
-- is asked again when the fish has not reached the hand.
local KILL_AT = 0.1        -- a live fish cannot be carried
local FIT_AT = 0.5         -- dead and settled: measure it and tell the plugin its carry
local HAND_AT = 0.8        -- the plugin's answer is in place: hand it over
local SHOW_AFTER = 0.4     -- after the hand-over, so it is not seen flying to the hand
local CARRY_SETTLE = 1.5   -- seconds after a hand-over before "not carrying" counts
local RETRY_AFTER = 1.5    -- seconds between hand-over asks (it took about 1.5 s when it worked)
local TRIES = 3            -- hand-overs asked before the fish is left where it is
local ROD_AFTER = 1.0      -- seconds in the hand before the rod is taken out again
local SPAWN_WAIT = 10.0
local BEHIND = 0.6         -- metres behind the player, where the new fish waits unseen
local NEAR = 1.5           -- a fish this near a player who carries another one is in the other hand
local BONES_TO, BONE_GAP = 120, 8
-- The rod as the weapon calls know it (weaponspec_sports_fishingrod_default, see
-- game/cooler_store). The hand-over puts the rod away.
local ROD = 0xCCCA787D
local ONE_HAND = { hand = true, small = true, hang = true, own = true }

local call = Guard.call

local director: any = nil
local out: { [any]: boolean } = {}     -- every fish object that has a fish

local function valid(h: any): boolean
    return type(h) == "string" and vise.native.handle_valid(h)
end

local function delete(h: string?)
    if not (h and valid(h)) then return end
    -- a fish that came back out of a trunk's storage belongs to the game's storage script,
    -- which refuses a delete: take it back first
    call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
    call("ENTITY::DELETE_ENTITY", "buf->", buffer.fromstring(h))
end

-- What the player carries first (the game names one thing only), or nil.
function M.carried(ped: string): string?
    local h = call("PED::_GET_FIRST_ENTITY_PED_IS_CARRYING", "h->h", ped)
    return if valid(h) then h else nil
end

-- Whether `h` is one of the fish made here.
function M.is_ours(h: string?): boolean
    if not h then return false end
    for o in out do
        if o.fish == h then return true end
    end
    return false
end

-- Call once every tick, before the fish objects' own ticks.
function M.tick_all(dt: number)
    if director then pcall(function() director:tick(dt) end) end
end

-- TEMPORARY research (2026-12-20): a dead animal of `model` a step ahead of the player, to
-- compare the game's own trunk stow and take-out of a real carcass with a fish's.
local carcass: { h: string, t: number }? = nil
function M.research_carcass(ped: string, model: string): boolean
    if not director then
        local ok, d = pcall(function() return NpcDirector.Director.new({ default_cleanup_mode = "delete" }) end)
        if not ok or not d then return false end
        director = d
    end
    local x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    local fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", ped)
    if type(x) ~= "number" or type(fx) ~= "number" or type(fy) ~= "number" then return false end
    return (pcall(function()
        director:spawn_async({ model = model, x = x + fx * 1.2, y = y + fy * 1.2, z = z, snap_ground = false,
            search_radius = 3.0, timeout_ms = 8000 },
            function(h: string?, err: string?)
                vise.log("[reel] research: carcass " .. (if h then "made" else "not made: " .. tostring(err)))
                if h then carcass = { h = h, t = 0.3 } end
                if h then pcall(vise.native.call, "ENTITY::_SET_PORTABLE_ENTITY_STEALABLE", "h,b->", h, false) end
            end)
    end))
end
function M.research_tick(dt: number)
    local c = carcass
    if not c then return end
    c.t -= dt
    if c.t > 0 then return end
    carcass = nil
    call("ENTITY::SET_ENTITY_HEALTH", "h,i32,u64,u64,b,b->", c.h, 0, "0x0000000000000000", "0x0000000000000000", false, false)
end

local Hand = {}
Hand.__index = Hand

function M.new(): any
    return setmetatable({
        fish = nil :: string?,
        model = "",
        stage = "none",                -- none, coming, hand, ground
        stage_for = 0.0,
        age = 0.0,                     -- seconds since the fish appeared
        killed = false, fitted = false, shown = false,
        picked = nil :: Carry.Pick?,
        serial = 0,                    -- a fish that turns up for an older request is removed
        tries = 0,
        hold = false,                  -- made ready but not handed over until go()
        rod = false,                   -- take the rod out again once the fish is in the hand
    }, Hand)
end

-- "none", "coming" (on its way to the hand), "hand" or "ground" (dropped or thrown).
function Hand.state(self: any): string
    return self.stage
end

-- The fish itself, or nil.
function Hand.entity(self: any): string?
    return self.fish
end

-- The carry it was given (data/carry), once measured.
function Hand.carry(self: any): Carry.Pick?
    return self.picked
end

-- Asks the game to take a fish that lies somewhere (state "ground") back into the hand: for a
-- fish in a vehicle's storage, which the game's own list does not show (2026-12-20). FIRST TRY.
function Hand.take(self: any, ped: string): boolean
    local f = self.fish
    if not f or self.stage ~= "ground" then return false end
    if not self.picked then self:_fit(ped) end   -- a fish found again after a reload (adopt)
    local p = self.picked
    if not p then return false end
    call("TASK::_REQUEST_CARRIABLE_CONFIG", "u32,h->", p.config, ped)
    call("TASK::TASK_CARRIABLE", "h,u32,h,i32,i32->", f, p.config, ped, 0, 0)
    return not Guard.off("TASK::TASK_CARRIABLE")
end

-- Where the fish is, or nil.
function Hand.pos(self: any): (number?, number?, number?)
    local h = self.fish
    if not h then return nil, nil, nil end
    local x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
    if type(x) ~= "number" then return nil, nil, nil end
    return x, y, z
end

-- Forgets the fish without touching it: something else (the cooler store) removes it.
function Hand.release(self: any)
    self.serial += 1
    self.fish, self.stage, self.picked = nil, "none", nil
    out[self] = nil
end

function Hand.remove(self: any)
    local f = self.fish
    self:release()
    delete(f)
end

-- Starts putting a fish of `model` (its ID as "0x..." text) into the player's hand. With
-- `rod`, the rod is taken out again afterwards (one-hand carries only). False when the
-- game would not take the request. A fish this object already has is removed first.
-- With `at` (x, y, z) the fish is made there instead of behind the player, and waits,
-- ready, until go() is called: for a fish that comes out of a cooler.
function Hand.give(self: any, ped: string, model: string, rod: boolean?, at: { number }?): boolean
    self:remove()
    if not director then
        local ok, d = pcall(function() return NpcDirector.Director.new({ default_cleanup_mode = "delete" }) end)
        if not ok or not d then return false end
        director = d
    end
    local x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    if type(x) ~= "number" then return false end
    local fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", ped)
    if type(fx) ~= "number" or type(fy) ~= "number" then fx, fy = 0, 1 end
    self.model = model
    self.stage, self.stage_for, self.age = "coming", 0.0, 0.0
    self.killed, self.fitted, self.shown, self.picked = false, false, false, nil
    self.tries, self.rod, self.hold = 0, rod == true, at ~= nil
    local sx, sy, sz = x - fx * BEHIND, y - fy * BEHIND, z
    if at then sx, sy, sz = at[1], at[2], at[3] end
    local mine = self.serial
    local ok = pcall(function()
        director:spawn_async({ model = model, x = sx, y = sy, z = sz, snap_ground = false,
            search_radius = 3.0, timeout_ms = 8000 },
            function(h: string?, _err: string?)
                if not h then return end
                if mine ~= self.serial then
                    delete(h)
                    return
                end
                self.fish, self.age = h, 0.0
                out[self] = true
                call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, false)
                -- FIRST TRY (2026-12-20): people nearby react to a fish taken out of the cooler
                -- as to a theft; the game's "can be stolen" bit on a carried thing, cleared.
                call("ENTITY::_SET_PORTABLE_ENTITY_STEALABLE", "h,b->", h, false)
                for _, i in Carry.FLAGS do
                    call("ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,u64,b->", h, Carry.flag_mask(i), true)
                end
            end)
    end)
    if not ok then
        self:release()
        return false
    end
    return true
end

-- Lets a fish made with `at` go to the hand (as soon as it is ready).
function Hand.go(self: any)
    self.hold = false
end

-- Measures the fish, picks its carry and tells the plugin.
local function fit(self: any, f: string, ped: string)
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
    local p = Carry.pick(self.model, length, nose)
    self.picked = p
    for _, msg in Carry.pose_messages(p.action, p.pose) do
        Guard.try("events.emit", vise.events.emit, EV_POSE, msg)
    end
    Guard.try("events.emit", vise.events.emit, EV_SET, string.format("%s 0x%08X", self.model, p.config))
    call("TASK::_REQUEST_CARRIABLE_CONFIG", "u32,h->", p.config, ped)
    vise.log(string.format("[reel] fish in hand: %.2f m, %s carry 0x%08X", length, p.kind, p.config))
end

function Hand._fit(self: any, ped: string)
    local f = self.fish
    if f then fit(self, f, ped) end
end

-- A handle as text for the save, and back. Nil when the text is not a handle.
function M.handle_text(h: string): string
    local hex: { string } = {}
    for i = 1, #h do table.insert(hex, string.format("%02X", string.byte(h, i))) end
    return table.concat(hex)
end

function M.handle_from(text: string): string?
    if #text == 0 or #text % 2 ~= 0 then return nil end
    local bytes: { string } = {}
    for i = 1, #text, 2 do
        local n = tonumber(string.sub(text, i, i + 1), 16)
        if not n then return nil end
        table.insert(bytes, string.char(n))
    end
    return table.concat(bytes)
end

-- The game's model of a fish as text, for telling after a reload that a handle is still
-- that fish.
function Hand.model_text(self: any): string
    local f = self.fish
    return if f then tostring(call("ENTITY::GET_ENTITY_MODEL", "h->u64", f)) else ""
end

-- A fish that lies in a vehicle stays in the world when the mod is reloaded: it is taken
-- off the list of things removed with the script.
function Hand.keep(self: any)
    local f = self.fish
    if f and director then pcall(function() director:untrack(f) end) end
end

-- A fish object for a fish that is already in the world (kept through a reload), lying
-- somewhere. Nil when `handle` is no longer that fish. `model` = the species' ID text.
function M.adopt(handle: string, model: string, model_text: string): any?
    if not valid(handle) or call("ENTITY::DOES_ENTITY_EXIST", "h->b", handle) ~= true then return nil end
    if tostring(call("ENTITY::GET_ENTITY_MODEL", "h->u64", handle)) ~= model_text then return nil end
    local self = M.new()
    self.fish, self.model = handle, model
    self.stage, self.killed, self.fitted, self.shown = "ground", true, true, true
    out[self] = true
    return self
end

-- Whether the player holds this fish: it is what the game names as carried, or the game
-- names another of our fish and this one is at the player (the other hand).
local function held(self: any, f: string, ped: string): boolean
    local first = M.carried(ped)
    if first == f then return true end
    if not M.is_ours(first) then return false end
    local x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", f, true)
    local px, py, pz = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    if type(x) ~= "number" or type(px) ~= "number" then return false end
    return (x - px) ^ 2 + (y - py) ^ 2 + (z - pz) ^ 2 < NEAR ^ 2
end

local function show(self: any, f: string)
    if self.shown then return end
    self.shown = true
    call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", f, true)
end

-- Call every tick with the player. Returns "in_hand" when the fish reaches the hand (also
-- after the game's own pick-up), "let_go" when the player has dropped or thrown it (or
-- the game never took it), "lost" when it never came or is gone from the world, else nil.
function Hand.tick(self: any, dt: number, ped: string?): string?
    if self.stage == "none" then return nil end
    self.stage_for += dt
    local f = self.fish
    if not f then
        if self.stage_for >= SPAWN_WAIT then
            self:release()
            return "lost"
        end
        return nil
    end
    if call("ENTITY::DOES_ENTITY_EXIST", "h->b", f) == false then
        self:release()
        return "lost"
    end
    if not ped then return nil end
    self.age += dt

    if self.stage == "coming" then
        if not self.killed and self.age >= KILL_AT then
            self.killed = true
            call("ENTITY::SET_ENTITY_HEALTH", "h,i32,u64,u64,b,b->", f, 0,
                "0x0000000000000000", "0x0000000000000000", false, false)
        end
        if not self.fitted and self.age >= FIT_AT then
            self.fitted = true
            fit(self, f, ped)
        end
        local p = self.picked
        if p and self.age >= HAND_AT and not self.hold then
            local got = M.carried(ped) == f
                or (self.tries > 0 and self.stage_for >= CARRY_SETTLE and held(self, f, ped))
            if got then
                -- the game has it already (an earlier ask, or its own pick-up)
                self.stage, self.stage_for = "hand", 0.0
                vise.log(string.format("[reel] fish reached the hand %.1f s after it appeared (ask %d)", self.age, self.tries))
                return "in_hand"
            end
            if self.tries >= TRIES then
                vise.log("[reel] the game did not take the fish into the hand")
                show(self, f)
                self.stage, self.stage_for = "ground", 0.0
                return "let_go"
            end
            if self.tries == 0 or self.stage_for >= RETRY_AFTER then
                self.tries += 1
                self.stage_for = 0.0
                call("TASK::TASK_CARRIABLE", "h,u32,h,i32,i32->", f, p.config, ped, 0, 0)
                if Guard.off("TASK::TASK_CARRIABLE") then
                    self:remove()
                    return "lost"
                end
            end
        end
        return nil
    end

    local mine = held(self, f, ped)
    if self.stage == "hand" then
        if self.stage_for >= SHOW_AFTER then show(self, f) end
        if self.rod and M.carried(ped) == f and self.stage_for >= ROD_AFTER then
            self.rod = false
            local p = self.picked
            local rod = call("WEAPON::GET_CURRENT_PED_WEAPON_ENTITY_INDEX", "h,i32->h", ped, 0)
            if p and ONE_HAND[p.kind] and not valid(rod) then
                call("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", ped, ROD, true, 0, false, false, 4)
                vise.log("[reel] rod taken out again")
            end
        end
        if not mine and self.stage_for >= CARRY_SETTLE then
            self.stage, self.stage_for = "ground", 0.0
            return "let_go"
        end
    elseif mine then
        show(self, f)
        self.stage, self.stage_for = "hand", CARRY_SETTLE
        return "in_hand"
    end
    return nil
end

return M
