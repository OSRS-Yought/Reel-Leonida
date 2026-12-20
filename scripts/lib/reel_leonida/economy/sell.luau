-- reel_leonida/economy/sell: quoting and committing a sale of cooler fish.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- A quote prices the fish in cooler order, each one lowering the price of the next fish of
-- its water, on a copy of the market: nothing real changes. A commit quotes, asks for the
-- money, and only when the money arrived takes the fish out and moves the market.
-- No game calls in this file: the caller passes `pay` in.

local Price = require("reel_leonida/economy/price")
local Species = require("reel_leonida/data/species")

export type Water = "salt" | "fresh"
export type Line = { index: number, fish: any, price: number }
export type Quote = { lines: { Line }, total: number }

local M = {}

-- A species the roster does not know counts as saltwater.
function M.water_of(species: string): Water
    local row = Species.by_model[species]
    return if row and row.water == "fresh" then "fresh" else "salt"
end

-- `mods` is the buyer's rate per water (their own rate, times the top-buyer bonus where
-- they are the day's top buyer). With `only`, fish of the other water are left out.
function M.quote(cooler: any, market: any, mods: { salt: number, fresh: number }, day: number, only: Water?): Quote
    local shadow = market:copy()
    local lines: { Line } = {}
    local total = 0
    for index, fish in cooler:list() do
        local water = M.water_of(fish.species)
        if only == nil or only == water then
            local rate = if water == "fresh" then mods.fresh else mods.salt
            local price = Price.quote(fish, Species.by_model[fish.species], rate, shadow:multiplier(fish.species, water, day))
            shadow:sold(water)
            table.insert(lines, { index = index, fish = fish, price = price })
            total += price
        end
    end
    return { lines = lines, total = total }
end

-- Sells what quote() would list. `pay(total)` must return a number when the money was
-- paid and nil when it was not. Returns the amount paid, or nil and "empty" or "wallet".
function M.commit(cooler: any, market: any, mods: { salt: number, fresh: number }, day: number,
    pay: (amount: number) -> number?, only: Water?): (number?, string?)
    local q = M.quote(cooler, market, mods, day, only)
    if #q.lines == 0 then return nil, "empty" end
    local ok, answer = pcall(pay, q.total)
    if not ok or answer == nil then return nil, "wallet" end
    -- highest slot first, so the slots still to go keep their numbers
    for i = #q.lines, 1, -1 do
        cooler:remove(q.lines[i].index)
    end
    for _, line in q.lines do
        market:sold(M.water_of(line.fish.species))
    end
    return q.total, nil
end

-- Sells the one fish at cooler slot `index`, at what it fetches as the next fish sold.
-- Returns the amount paid and the fish, or nil and "empty" or "wallet".
function M.commit_one(cooler: any, market: any, mods: { salt: number, fresh: number }, day: number,
    pay: (amount: number) -> number?, index: number): (number?, any)
    local fish = cooler:list()[index]
    if not fish then return nil, "empty" end
    local water = M.water_of(fish.species)
    local rate = if water == "fresh" then mods.fresh else mods.salt
    local price = Price.quote(fish, Species.by_model[fish.species], rate, market:multiplier(fish.species, water, day))
    local ok, answer = pcall(pay, price)
    if not ok or answer == nil then return nil, "wallet" end
    cooler:remove(index)
    market:sold(water)
    return price, fish
end

return M
