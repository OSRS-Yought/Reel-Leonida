-- reel_leonida/economy/sell: quoting and committing a sale of cooler fish.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- A quote prices the fish in cooler order at the buyer's demand level for each fish's
-- water; every fish counts as a sale, so a big catch can walk the buyer's level down part
-- way through. It runs on a copy of the market: nothing real changes. A commit quotes, asks for the
-- money, and only when the money arrived takes the fish out and moves the market.
-- No game calls in this file: the caller passes `pay` in.

local Price = require("reel_leonida/economy/price")
local Species = require("reel_leonida/data/species")
local Freshness = require("reel_leonida/inventory/freshness")

export type Water = "salt" | "fresh"
export type Line = { index: number, fish: any, price: number }
export type Quote = { lines: { Line }, total: number }

local M = {}

-- A species the roster does not know counts as saltwater.
function M.water_of(species: string): Water
    local row = Species.by_model[species]
    return if row and row.water == "fresh" then "fresh" else "salt"
end

export type Buyer = { id: string, buyer_mod: number, kind: string? }

-- A Spoiled fish is chum: a bait shop takes it, for little; no one else does.
function M.takes(buyer: Buyer, fish: any): boolean
    return Freshness.grade(fish) < 3 or buyer.kind == "bait_shop"
end

-- `buyer` is the sell point: its id picks the demand levels, its buyer_mod is the place's
-- own rate. With `only`, fish of the other water are left out.
function M.quote(cooler: any, market: any, buyer: Buyer, day: number, only: Water?): Quote
    local shadow = market:copy()
    local lines: { Line } = {}
    local total = 0
    for index, fish in cooler:list() do
        local water = M.water_of(fish.species)
        if (only == nil or only == water) and M.takes(buyer, fish) then
            local price = Price.quote(fish, Species.by_model[fish.species], buyer.buyer_mod,
                shadow:multiplier(buyer.id, water, day))
            shadow:sold_to(buyer.id, water)
            table.insert(lines, { index = index, fish = fish, price = price })
            total += price
        end
    end
    return { lines = lines, total = total }
end

-- Sells what quote() would list. `pay(total)` must return a number when the money was
-- paid and nil when it was not. Returns the amount paid, or nil and "empty" or "wallet".
function M.commit(cooler: any, market: any, buyer: Buyer, day: number,
    pay: (amount: number) -> number?, only: Water?): (number?, string?)
    local q = M.quote(cooler, market, buyer, day, only)
    if #q.lines == 0 then return nil, "empty" end
    local ok, answer = pcall(pay, q.total)
    if not ok or answer == nil then return nil, "wallet" end
    -- highest slot first, so the slots still to go keep their numbers
    for i = #q.lines, 1, -1 do
        cooler:remove(q.lines[i].index)
    end
    for _, line in q.lines do
        market:sold_to(buyer.id, M.water_of(line.fish.species))
    end
    return q.total, nil
end

-- Sells the one fish at cooler slot `index`, at what it fetches as the next fish sold.
-- Returns the amount paid and the fish, or nil and "empty", "spoiled" or "wallet".
function M.commit_one(cooler: any, market: any, buyer: Buyer, day: number,
    pay: (amount: number) -> number?, index: number): (number?, any)
    local fish = cooler:list()[index]
    if not fish then return nil, "empty" end
    if not M.takes(buyer, fish) then return nil, "spoiled" end
    local water = M.water_of(fish.species)
    local price = Price.quote(fish, Species.by_model[fish.species], buyer.buyer_mod,
        market:multiplier(buyer.id, water, day))
    local ok, answer = pcall(pay, price)
    if not ok or answer == nil then return nil, "wallet" end
    cooler:remove(index)
    market:sold_to(buyer.id, water)
    return price, fish
end

return M
