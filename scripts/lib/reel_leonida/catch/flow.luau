-- reel_leonida/catch/flow: a caught fish in hand, from held to weighed to kept or released.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- A state machine with no game calls. The entry script feeds it what the game adapter sees
-- on each poll and gets told when the view (what the catch card should say) changes.
--
--   local flow = Flow.new({ cooler, resolve = Weight.resolve, remove_fish, on_change, on_kept })
--   flow:poll(dt, snap)        every poll
--   flow:keep()                when the player presses Keep
--   flow:snapshot()            before a hot reload; pass it to Flow.new afterwards

local Species = require("reel_leonida/data/species")
local Fish = require("reel_leonida/inventory/fish")
local Tuning = require("reel_leonida/data/tuning")

local Flow = {}
Flow.__index = Flow

export type Snap = {
    fish: string?, model: string?, lure: string?,
    x: number, y: number, z: number,
    day: number, hour: number, unix: number,
    in_mission: boolean,
}
export type View = {
    species_name: string,
    weight: any?,            -- catch/weight's Weight, nil until weighed
    known: boolean,
    can_keep: boolean,
    reason: string?,         -- why not: "unknown_species", "not_weighed", "full"
}

local logged_unknown: { [string]: boolean } = {}

local function view_key(v: View?): string
    if v == nil then return "" end
    local w = v.weight
    return table.concat({ v.species_name, tostring(v.known), tostring(v.can_keep), tostring(v.reason),
        if w then tostring(w.weight_oz) .. tostring(w.source) else "-" }, "|")
end

local function valid_weight(w: any): boolean
    return type(w) == "table" and type(w.weight_oz) == "number" and w.weight_oz >= 1
        and (w.source == "game" or w.source == "estimated")
end

-- deps = { cooler, resolve, remove_fish, on_change, on_kept }. `snapshot` is what
-- snapshot() returned before a hot reload; anything else is ignored.
function Flow.new(deps: { [string]: any }, snapshot: any?)
    local self = setmetatable({
        deps = deps,
        held = nil :: string?,       -- the fish in hand
        model = nil :: string?,
        held_for = 0.0,
        weight = nil :: any?,
        waited = false,              -- the fallback weight was asked for
        ignored = nil :: string?,    -- a fish already kept, until it stops being held
        mission = false,
        last = nil :: Snap?,
        shown = "",                  -- key of the view last passed to on_change
        told = false,                -- on_change was called at least once for this hold
    }, Flow)
    if type(snapshot) == "table" then
        local s = snapshot
        if type(s.held) == "string" and #s.held == 16 then
            self.held = s.held
            self.model = if type(s.model) == "string" then s.model else nil
            self.held_for = if type(s.held_for) == "number" then s.held_for else 0.0
            self.weight = if valid_weight(s.weight) then s.weight else nil
            self.waited = s.waited == true
        end
        if type(s.ignored) == "string" and #s.ignored == 16 then self.ignored = s.ignored end
    end
    return self
end

-- What a new script needs to carry on from here.
function Flow:snapshot(): any
    return { held = self.held, model = self.model, held_for = self.held_for, weight = self.weight,
        waited = self.waited, ignored = self.ignored }
end

function Flow:_view(): View?
    if self.held == nil or self.mission then return nil end
    local species = self.model and Species.by_id[self.model]
    if not species then
        return { species_name = "Unknown fish", weight = self.weight, known = false, can_keep = false,
            reason = "unknown_species" }
    end
    local reason: string? = nil
    if self.weight == nil then
        reason = "not_weighed"
    elseif self.deps.cooler:free() < 1 then
        reason = "full"
    end
    return { species_name = species.name, weight = self.weight, known = true, can_keep = reason == nil,
        reason = reason }
end

function Flow:_tell()
    local view = self:_view()
    local key = view_key(view)
    if key == self.shown then return end
    self.shown = key
    self.deps.on_change(view)
end

function Flow:_drop()
    self.held, self.model, self.held_for, self.weight, self.waited = nil, nil, 0.0, nil, false
end

function Flow:poll(dt: number, snap: Snap)
    self.last = snap
    self.mission = snap.in_mission == true
    local fish = snap.fish

    if fish == nil then
        self.ignored = nil
        self:_drop()
        self:_tell()
        return
    end
    if fish == self.ignored then
        -- already kept; the game has not let go of it yet
        self:_drop()
        self:_tell()
        return
    end
    self.ignored = nil

    if fish ~= self.held then
        self:_drop()
        self.held, self.model = fish, snap.model
        local model = snap.model
        if model and not Species.by_id[model] and not logged_unknown[model] then
            logged_unknown[model] = true
            vise.log("[reel] unknown fish model " .. model)
        end
    else
        self.held_for += dt
        if self.model == nil then self.model = snap.model end
    end

    if self.weight == nil and not self.mission then
        local ctx = { hour = snap.hour, in_hotspot = false }
        -- With no model, resolve only answers with the game's own weight (no estimate).
        local w = self.deps.resolve(fish, nil, ctx)
        if not valid_weight(w) and not self.waited and self.held_for >= Tuning.WEIGHT_WAIT then
            self.waited = true
            w = self.deps.resolve(fish, self.model, ctx)
        end
        if valid_weight(w) then self.weight = w end
    end
    self:_tell()
end

-- Keeps the fish in hand. Returns true, or false and why:
-- "mission", "nothing_held", "unknown_species", "not_weighed", "full", "remove_failed".
function Flow:keep(): (boolean, string?)
    if self.mission then return false, "mission" end
    local fish, snap = self.held, self.last
    if fish == nil or snap == nil then return false, "nothing_held" end
    local species = self.model and Species.by_id[self.model]
    if not species then return false, "unknown_species" end
    local w = self.weight
    if w == nil then return false, "not_weighed" end

    local record = Fish.new({
        species = species.model, oz = w.weight_oz, source = w.source, size_class = w.size_class,
        lure = snap.lure, x = snap.x, y = snap.y, z = snap.z, day = snap.day, hour = snap.hour,
        unix = snap.unix,
    })
    if record == nil then return false, "not_weighed" end
    local cooler = self.deps.cooler
    local added, why = cooler:add(record)
    if not added then return false, why or "full" end
    if not self.deps.remove_fish(fish) then
        cooler:remove(cooler:count())
        return false, "remove_failed"
    end

    self.ignored = fish
    self:_drop()
    self:_tell()
    self.deps.on_kept(record)
    return true, nil
end

return Flow
