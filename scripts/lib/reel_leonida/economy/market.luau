-- reel_leonida/economy/market: demand that shifts with what you sell.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- Demand is kept per water category, "salt" and "fresh", not per fish. Every sale lowers
-- its category a little; in-game days bring it back. Two species are "wanted" each day
-- and pay a bonus, and one buyer a day is the top payer for each water. Wanted fish and
-- the top buyer are pure functions of the day, so they need no saved state.
-- No game calls in this file.

local Tuning = require("reel_leonida/data/tuning")

export type Water = "salt" | "fresh"

local Market = {}
Market.__index = Market

local WATERS = { "salt", "fresh" }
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

-- `state` is what state() returned earlier (from a save); anything odd in it is cleaned.
-- `wanted_pool` is the list of models that can be wanted.
function Market.new(state: any?, wanted_pool: { string })
    local mult: { [string]: number } = {}
    local last_day = 0
    if type(state) == "table" then
        if type(state.last_day) == "number" and state.last_day == state.last_day then
            last_day = math.floor(state.last_day)
        end
        if type(state.mult) == "table" then
            for _, water in WATERS do
                local v = state.mult[water]
                if type(v) == "number" and v == v then
                    v = math.clamp(v, Tuning.MULT_MIN, Tuning.MULT_MAX)
                    if math.abs(v - 1) > EPSILON then mult[water] = v end
                end
            end
        end
    end
    return setmetatable({ last_day = last_day, mult = mult, pool = wanted_pool or {} }, Market)
end

-- Moves every shifted category back toward 1.0 for the days that passed. A day that is
-- lower than the last one (an older save, a clock change) recovers nothing.
function Market:advance(day: number)
    day = math.floor(day)
    local days = math.clamp(day - self.last_day, 0, Tuning.MAX_DAY_JUMP)
    self.last_day = day
    if days <= 0 then return end
    local step = Tuning.RECOVER_PER_DAY * days
    for water, v in self.mult do
        local nv = if v < 1 then math.min(1, v + step) else math.max(1, v - step)
        self.mult[water] = if math.abs(nv - 1) <= EPSILON then nil else nv
    end
end

-- What a species of that water pays today, as a multiplier.
function Market:multiplier(species: string, water: Water, day: number): number
    local v = self.mult[water] or 1.0
    if table.find(Market.wanted(day, self.pool), species) then v *= Tuning.WANTED_BONUS end
    return math.clamp(v, Tuning.MULT_MIN, Tuning.MULT_MAX)
end

-- One fish of that water was sold.
function Market:sold(water: Water)
    local v = math.max(Tuning.MULT_MIN, (self.mult[water] or 1.0) - Tuning.FLOOD_STEP)
    self.mult[water] = if math.abs(v - 1) <= EPSILON then nil else v
end

-- -1 below normal, 1 above, 0 at normal.
function Market:trend(water: Water): number
    local v = self.mult[water] or 1.0
    return if v < 1 - EPSILON then -1 elseif v > 1 + EPSILON then 1 else 0
end

function Market:demand(water: Water): string
    local v = self.mult[water] or 1.0
    if v >= Tuning.DEMAND_HIGH - EPSILON then return "HIGH" end
    if v >= Tuning.DEMAND_MEDIUM - EPSILON then return "MEDIUM" end
    return "LOW"
end

-- What a save keeps. Only categories away from 1.0 are listed.
function Market:state(): { last_day: number, mult: { [string]: number } }
    return { last_day = self.last_day, mult = table.clone(self.mult) }
end

-- A separate market with the same numbers, for quoting without changing this one.
function Market:copy()
    return Market.new(self:state(), self.pool)
end

return Market
