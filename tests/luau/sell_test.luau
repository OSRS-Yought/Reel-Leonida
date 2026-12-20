-- Sale quotes and commits.
local Sell = require("reel_leonida/economy/sell")
local Cooler = require("reel_leonida/inventory/cooler")
local Market = require("reel_leonida/economy/market")
local Fish = require("reel_leonida/inventory/fish")

local P, BASS = "crf_permit_generic_m_00", "crf_bass_largemouth_m_00"
local POOL = { P, "a", "b", "c" }
local Tuning = require("reel_leonida/data/tuning")
local IDS = { "anchor", "chucks", "nates" }
-- a day permit is not wanted and the anchor is at HIGH (rate 1.0) for both waters
local day = 1000
while table.find(Market.wanted(day, POOL), P) or Market.base_level(day, "anchor", "salt", IDS) ~= 3
    or Market.base_level(day, "anchor", "fresh", IDS) ~= 3 do day += 1 end
local function fish(species, oz)
    return (Fish.new({ species = species, oz = oz, source = "game", x = 0, y = 0, z = 0, day = day, hour = 7, unix = 1 }))
end
local EVEN = { id = "anchor", buyer_mod = 1.0 }
local function setup(list)
    return Cooler.new(12, list), Market.new({ last_day = day, sold = {} }, POOL, IDS)
end

local cooler, market = setup({ fish(P, 257), fish(P, 257) })
local q = Sell.quote(cooler, market, EVEN, day)
check(#q.lines == 2 and q.lines[1].price == 233 and q.lines[2].price == 233 and q.total == 466,
    "two permits at HIGH quote 233 each")
check(q.lines[1].index == 1 and q.lines[2].index == 2 and q.lines[2].fish.oz == 257, "lines name the cooler slot and fish")
check(next(market:state().sold) == nil and cooler:count() == 2, "a quote changes nothing real")

local paid, why = Sell.commit(cooler, market, EVEN, day, function(_amount) return nil end)
check(paid == nil and why == "wallet" and cooler:count() == 2 and next(market:state().sold) == nil,
    "a refused payment leaves the cooler and market untouched")

local calls = {}
paid, why = Sell.commit(cooler, market, EVEN, day, function(amount) table.insert(calls, amount); return 5000 end)
check(paid == 466 and why == nil and #calls == 1 and calls[1] == 466, "pay is called once with the total")
check(cooler:count() == 0 and market:state().sold["anchor/salt"] == 2, "sold fish leave and count against that buyer")

local never = 0
paid, why = Sell.commit(cooler, market, EVEN, day, function() never += 1; return 1 end)
check(paid == nil and why == "empty" and never == 0, "an empty cooler sells nothing and never calls pay")

cooler, market = setup({ fish(P, 257), fish(BASS, 48), fish(P, 100) })
q = Sell.quote(cooler, market, EVEN, day, "fresh")
check(#q.lines == 1 and q.lines[1].index == 2 and q.lines[1].fish.species == BASS, "only = fresh quotes just the freshwater fish")
paid = Sell.commit(cooler, market, EVEN, day, function(a) return a end, "fresh")
check(paid == q.total and cooler:count() == 2 and cooler:list()[1].species == P and cooler:list()[2].oz == 100,
    "and sells just that one, keeping the others in order")
check(market:state().sold["anchor/fresh"] == 1 and market:state().sold["anchor/salt"] == nil, "only the freshwater count moved")
paid, why = Sell.commit(cooler, market, EVEN, day, function(a) return a end, "fresh")
check(paid == nil and why == "empty" and cooler:count() == 2, "nothing of that water left is empty")

cooler, market = setup({ fish(P, 257) })
check(Sell.quote(cooler, market, { id = "anchor", buyer_mod = 0.7 }, day).lines[1].price == 163, "the place's own rate applies")
local big_list = {}
for _ = 1, Tuning.SALES_PER_LEVEL + 1 do table.insert(big_list, fish(P, 257)) end
cooler, market = setup(big_list)
q = Sell.quote(cooler, market, EVEN, day)
check(q.lines[Tuning.SALES_PER_LEVEL].price == 233 and q.lines[Tuning.SALES_PER_LEVEL + 1].price == 187,
    "a big catch walks the buyer down a level part way through")
check(Sell.commit(cooler, market, EVEN, day, function(a) return a end) == q.total and market:demand("anchor", "salt", day) == "MEDIUM",
    "and the sale pays what was quoted and leaves the buyer at MEDIUM")

cooler, market = setup({ fish("crf_not_in_roster_m_00", 160) })
q = Sell.quote(cooler, market, EVEN, day)
check(q.total == 80, "a species the roster does not know sells at the default price")
Sell.commit(cooler, market, EVEN, day, function(a) return a end)
check(market:state().sold["anchor/salt"] == 1, "and counts as saltwater")

-- a pay that raises is a refused payment, not a lost cooler
cooler, market = setup({ fish(P, 257) })
paid, why = Sell.commit(cooler, market, EVEN, day, function() error("boom") end)
check(paid == nil and why == "wallet" and cooler:count() == 1, "a pay that fails outright sells nothing")

-- one fish from the list
cooler, market = setup({ fish(P, 257), fish(BASS, 48), fish(P, 257) })
local one, sold_fish = Sell.commit_one(cooler, market, EVEN, day, function(a) return a end, 3)
check(one == 233 and sold_fish.species == P and cooler:count() == 2 and cooler:list()[2].species == BASS,
    "one fish sells at the first-fish price and the others stay in order")
check(market:state().sold["anchor/salt"] == 1 and market:state().sold["anchor/fresh"] == nil, "and counts only against its own water")
one, why = Sell.commit_one(cooler, market, EVEN, day, function(a) return a end, 9)
check(one == nil and why == "empty" and cooler:count() == 2, "a slot with no fish sells nothing")
one, why = Sell.commit_one(cooler, market, EVEN, day, function() return nil end, 1)
check(one == nil and why == "wallet" and cooler:count() == 2, "a refused payment keeps the fish")
