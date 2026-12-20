-- reel_leonida/economy/market: demand that shifts with what you sell.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- Every buyer has a demand level for each water category ("salt", "fresh") each day:
-- LOW, MEDIUM, HIGH or HIGHEST. The level is what the buyer's map card says AND what sets
-- the price (Tuning.LEVEL_MULT), so the word and the money cannot disagree. One buyer a
-- day is at HIGHEST for each water; the others start the day at LOW, MEDIUM or HIGH. Fish
-- sold to a buyer lower that buyer's level for that water (Tuning.SALES_PER_LEVEL fish a
-- level); in-game days bring it back. Two species are "wanted" each day and pay a bonus.
-- The day's levels and wanted fish are pure functions of the day: only the sales are saved.
-- No game calls in this file.

local Tuning = require("reel_leonida/data/tuning")

export type Water = "salt" | "fresh"

local Market = {}
Market.__index = Market

local EPSILON = 1e-9

local function day_seed(day: number): number
    return (math.floor(day) * 2654435761) % 4294967296
end

-- The species wanted on a day: up to WANTED_COUNT different entries of `models`.
function Market.wanted(day: number, models: { string }): { string }
    local n = #models
    if n == 0 then return {} end
    local seed = day_seed(day)
    local first = seed % n + 1
    local picks = { models[first] }
    if n > 1 and Tuning.WANTED_COUNT > 1 then
        local second = (seed // n) % (n - 1) + 1
        if second >= first then second += 1 end
        table.insert(picks, models[second])
    end
    return picks
end

-- The buyer who pays most for that water on that day. The same whatever order the ids
-- come in.
function Market.top_buyer(day: number, water: Water, buyer_ids: { string }): string
    local ids = table.clone(buyer_ids)
    table.sort(ids)
    local seed = (math.floor(day) * 2654435761 + (if water == "fresh" then 40503 else 0)) % 4294967296
    return ids[seed % #ids + 1]
end

-- The level names, lowest first. A level is its index here.
Market.LEVELS = { "LOW", "MEDIUM", "HIGH", "HIGHEST" }
Market.HIGHEST = 4

local function text_seed(text: string): number
    local h = 2166136261
    for i = 1, #text do
        h = (bit32.bxor(h, string.byte(text, i)) * 16777619) % 4294967296
    end
    return h
end

-- The level a buyer starts a day at for a water, before any sales: HIGHEST for that day's
-- top buyer, otherwise LOW, MEDIUM or HIGH by the day, the buyer and the water.
-- `home` names buyers who sit on their own water (buyer id -> water): always HIGHEST there.
function Market.base_level(day: number, buyer: string, water: Water, buyer_ids: { string },
    home: { [string]: string }?): number
    if home and home[buyer] == water then return Market.HIGHEST end
    if #buyer_ids > 0 and Market.top_buyer(day, water, buyer_ids) == buyer then return Market.HIGHEST end
    -- hashed together, so that a buyer's two waters (and two buyers) are not tied to each other
    local seed = text_seed(string.format("%d|%s|%s", math.floor(day), buyer, water))
    return (seed // 7) % 3 + 1
end

local function key(buyer: string, water: string): string
    return buyer .. "/" .. water
end

-- `state` is what state() returned earlier (from a save); anything odd in it is cleaned.
-- `wanted_pool` is the list of models that can be wanted, `buyer_ids` every buyer's id.
function Market.new(state: any?, wanted_pool: { string }, buyer_ids: { string }?, home: { [string]: string }?)
    local sold: { [string]: number } = {}
    local last_day = 0
    if type(state) == "table" then
        if type(state.last_day) == "number" and state.last_day == state.last_day then
            last_day = math.floor(state.last_day)
        end
        if type(state.sold) == "table" then
            for k, v in state.sold do
                if type(k) == "string" and string.match(k, "^[^/|]+/%a+$") and type(v) == "number" and v == v then
                    v = math.clamp(v, 0, Tuning.SALES_MAX)
                    if v > EPSILON then sold[k] = v end
                end
            end
        end
    end
    return setmetatable({ last_day = last_day, sold = sold, pool = wanted_pool or {}, ids = buyer_ids or {}, home = home or {} }, Market)
end

-- Sales are forgotten at Tuning.SALES_RECOVER_PER_DAY a day. A day that is lower than the
-- last one (an older save, a clock change) recovers nothing.
function Market:advance(day: number)
    day = math.floor(day)
    local days = math.clamp(day - self.last_day, 0, Tuning.MAX_DAY_JUMP)
    self.last_day = day
    if days <= 0 then return end
    local step = Tuning.SALES_RECOVER_PER_DAY * days
    for k, v in self.sold do
        local nv = v - step
        self.sold[k] = if nv > EPSILON then nv else nil
    end
end

-- The buyer's level for that water right now: 1 (LOW) to 4 (HIGHEST).
function Market:level(buyer: string, water: Water, day: number): number
    local drop = (self.sold[key(buyer, water)] or 0) // Tuning.SALES_PER_LEVEL
    return math.max(1, Market.base_level(day, buyer, water, self.ids, self.home) - drop)
end

function Market:demand(buyer: string, water: Water, day: number): string
    return Market.LEVELS[self:level(buyer, water, day)]
end

-- What that buyer pays for a species of that water today, as a multiplier.
function Market:multiplier(buyer: string, species: string, water: Water, day: number): number
    local v = Tuning.LEVEL_MULT[self:level(buyer, water, day)]
    if table.find(Market.wanted(day, self.pool), species) then v *= Tuning.WANTED_BONUS end
    return v
end

-- What a species is worth with no buyer in mind (the catch card, the cooler list): the
-- HIGH level's rate, and the wanted bonus.
function Market:reference(species: string, day: number): number
    local v = Tuning.LEVEL_MULT[3]
    if table.find(Market.wanted(day, self.pool), species) then v *= Tuning.WANTED_BONUS end
    return v
end

-- One fish of that water was sold to that buyer.
function Market:sold_to(buyer: string, water: Water)
    local k = key(buyer, water)
    self.sold[k] = math.min(Tuning.SALES_MAX, (self.sold[k] or 0) + 1)
end

-- What a save keeps: only buyers and waters with sales not yet forgotten.
function Market:state(): { last_day: number, sold: { [string]: number } }
    return { last_day = self.last_day, sold = table.clone(self.sold) }
end

-- A separate market with the same numbers, for quoting without changing this one.
function Market:copy()
    return Market.new(self:state(), self.pool, self.ids, self.home)
end

return Market
