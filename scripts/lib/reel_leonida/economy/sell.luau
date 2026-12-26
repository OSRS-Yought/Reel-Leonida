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
-- handed over and nil when it was not; nothing is sold on nil or when pay fails outright.
--
-- With `refund` given, pay's number is the AMOUNT it paid, which may be less than asked (the
-- wallet at its limit and little room in BuckMe). Then the dearest fish that fit the amount
-- are sold, the others stay in the cooler, and what was paid over their price goes back
-- through refund(amount). "full" when not even one fish fits.
-- Returns what the sold fish were worth and nil, or nil and why; third, the fish sold.
function M.commit(cooler: any, market: any, buyer: Buyer, day: number,
    pay: (amount: number) -> number?, only: Water?, refund: ((amount: number) -> any)?): (number?, string?, { any }?)
    local q = M.quote(cooler, market, buyer, day, only)
    if #q.lines == 0 then return nil, "empty", nil end
    local ok, answer = pcall(pay, q.total)
    if not ok or type(answer) ~= "number" or answer ~= answer then return nil, "wallet", nil end
    local sell: { Line } = q.lines
    local worth = q.total
    if refund then
        local paid = math.clamp(math.floor(answer), 0, q.total)
        if paid < q.total then
            local by_price = table.clone(q.lines)
            table.sort(by_price, function(a: Line, b: Line)
                if a.price ~= b.price then return a.price > b.price end
                return a.index < b.index
            end)
            sell, worth = {}, 0
            for _, line in by_price do
                if worth + line.price <= paid then
                    table.insert(sell, line)
                    worth += line.price
                end
            end
            if paid > worth then pcall(refund, paid - worth) end
            if #sell == 0 then return nil, "full", nil end
            table.sort(sell, function(a: Line, b: Line) return a.index < b.index end)
        end
    end
    -- highest slot first, so the slots still to go keep their numbers
    local gone = {}
    for i = #sell, 1, -1 do
        cooler:remove(sell[i].index)
    end
    for _, line in sell do
        table.insert(gone, line.fish)
        market:sold_to(buyer.id, M.water_of(line.fish.species))
    end
    return worth, nil, gone
end

-- Sells the one fish in slot `index`. With `refund`, a part payment keeps the fish and gives
-- the part back ("full").
function M.commit_one(cooler: any, market: any, buyer: Buyer, day: number,
    pay: (amount: number) -> number?, index: number, refund: ((amount: number) -> any)?): (number?, any)
    local fish = cooler:list()[index]
    if not fish then return nil, "empty" end
    if not M.takes(buyer, fish) then return nil, "spoiled" end
    local water = M.water_of(fish.species)
    local price = Price.quote(fish, Species.by_model[fish.species], buyer.buyer_mod,
        market:multiplier(buyer.id, water, day))
    local ok, answer = pcall(pay, price)
    if not ok or type(answer) ~= "number" or answer ~= answer then return nil, "wallet" end
    if refund and answer < price then
        if answer >= 1 then pcall(refund, math.floor(answer)) end
        return nil, "full"
    end
    cooler:remove(index)
    market:sold_to(buyer.id, water)
    return price, fish
end

return M
