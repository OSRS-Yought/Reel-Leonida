-- Prices and the shifting market.
local Price = require("reel_leonida/economy/price")
local Market = require("reel_leonida/economy/market")
local Species = require("reel_leonida/data/species")
local P = "crf_permit_generic_m_00"
local permit = Species.by_model[P]
local f = { species = P, oz = 257, source = "game" }
check(Species.by_id["0x8D8BB9C60CC63D76"] == permit, "roster is keyed both ways")
check(Price.quote(f, permit, 1.0, 1.0) == 233, "16 lb 1 oz permit at the fish market")
check(Price.quote(f, permit, 0.7, 1.0) == 163, "same fish at a bait shop")
check(Price.quote({ species = "x", oz = 1, source = "game" }, nil, 0.7, 0.5) == 1, "never below $1")
check(Price.quote({ species = "x", oz = 160, source = "game" }, nil, 1.0, 1.0) == 80, "an unknown species uses the default price, no size bonus")
check(Price.quote({ species = P, oz = 16 * 60, source = "game" }, permit, 1.0, 1.0) == 1080, "the size bonus stops at the top of the range")
local day = 1000
while table.find(Market.wanted(day, { P, "a", "b", "c" }), P) do day += 1 end   -- a day permit is not wanted
local m = Market.new({ last_day = day, mult = {} }, { P, "a", "b", "c" })
check(m:demand("salt") == "HIGH", "a fresh market wants everything")
m:sold("salt"); m:sold("salt"); m:sold("salt")
check(math.abs(m:multiplier(P, "salt", day) - 0.94) < 1e-9 and m:trend("salt") == -1, "three saltwater sales flood by 0.06")
check(m:multiplier("some_bass", "fresh", day) == 1.0 and m:trend("fresh") == 0, "freshwater is untouched")
m:advance(day + 1)
check(m:multiplier(P, "salt", day) == 1.0 and next(m:state().mult) == nil, "a day recovers it and clears the entry")
for _ = 1, 40 do m:sold("salt") end
check(m:multiplier(P, "salt", day) == 0.5 and m:demand("salt") == "LOW", "the floor holds")
m:advance(day - 5)
check(m:state().last_day == day - 5 and m:state().mult.salt == 0.5, "a day going backwards changes nothing but the day")
m:advance(day - 5 + 1000)
check(m:state().mult.salt == nil, "a huge jump recovers fully and no further")
local ids = { "anchor", "chucks", "market" }
check(table.find(ids, Market.top_buyer(77, "salt", ids)) ~= nil, "the top buyer is one of the buyers")
check(Market.top_buyer(77, "salt", ids) == Market.top_buyer(77, "salt", { "market", "anchor", "chucks" }), "the same day and water give the same buyer, whatever the order")
local w = Market.wanted(77, { "a", "b", "c", "d" })
check(#w == 2 and w[1] ~= w[2], "two different wanted species")
check(Market.wanted(77, { "a", "b", "c", "d" })[1] == w[1], "the same day gives the same answer")
check(#Market.wanted(77, { "a" }) == 1 and #Market.wanted(77, {}) == 0, "a short pool gives what it has")

-- wanted bonus and medium demand
local wd = 2000
while not table.find(Market.wanted(wd, { P, "a", "b", "c" }), P) do wd += 1 end
local m2 = Market.new(nil, { P, "a", "b", "c" })
check(m2:multiplier(P, "salt", wd) == 1.5, "a wanted species pays the bonus")
for _ = 1, 6 do m2:sold("fresh") end
check(m2:demand("fresh") == "MEDIUM" and m2:demand("salt") == "HIGH", "demand words follow the category multiplier")
check(m2:state().mult.salt == nil and math.abs(m2:state().mult.fresh - 0.88) < 1e-9, "state holds only shifted categories")
local m3 = Market.new({ last_day = "x", mult = { salt = 9, fresh = "no", junk = 0.7 } }, {})
check(m3:state().last_day == 0 and m3:state().mult.salt == 2.0 and m3:state().mult.fresh == nil and m3:state().mult.junk == nil,
    "a damaged saved market is clamped and cleaned")
