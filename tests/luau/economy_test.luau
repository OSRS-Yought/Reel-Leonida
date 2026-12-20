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
local Tuning = require("reel_leonida/data/tuning")
local IDS = { "anchor", "chucks", "market" }
local POOL = { P, "a", "b", "c" }
-- a day permit is not wanted and the anchor starts at HIGH for saltwater
local day = 1000
while table.find(Market.wanted(day, POOL), P) or Market.base_level(day, "anchor", "salt", IDS) ~= 3 do day += 1 end
local m = Market.new({ last_day = day, sold = {} }, POOL, IDS)
check(m:level("anchor", "salt", day) == 3 and m:demand("anchor", "salt", day) == "HIGH", "with no sales a buyer is at the day's level")
check(m:multiplier("anchor", P, "salt", day) == Tuning.LEVEL_MULT[3], "and pays that level's rate")
local other = m:level("chucks", "salt", day)
for _ = 1, Tuning.SALES_PER_LEVEL - 1 do m:sold_to("anchor", "salt") end
check(m:level("anchor", "salt", day) == 3, "a few fish do not move the level")
m:sold_to("anchor", "salt")
check(m:demand("anchor", "salt", day) == "MEDIUM" and m:multiplier("anchor", P, "salt", day) == Tuning.LEVEL_MULT[2],
    "a level's worth of fish drops the buyer one level, word and price together")
check(m:level("chucks", "salt", day) == other, "another buyer is untouched")
check(m:level("anchor", "fresh", day) == Market.base_level(day, "anchor", "fresh", IDS), "and so is the buyer's other water")
m:advance(day + 1)
check(m:level("anchor", "salt", day) == 3 and next(m:state().sold) == nil, "a day brings the level back and clears the entry")
for _ = 1, 100 do m:sold_to("anchor", "salt") end
check(m:level("anchor", "salt", day) == 1 and m:demand("anchor", "salt", day) == "LOW" and m:state().sold["anchor/salt"] == Tuning.SALES_MAX,
    "the floor is LOW and the count is capped")
m:advance(day - 5)
check(m:state().last_day == day - 5 and m:state().sold["anchor/salt"] == Tuning.SALES_MAX, "a day going backwards changes nothing but the day")
m:advance(day - 5 + 1000)
check(next(m:state().sold) == nil, "a huge jump recovers fully and no further")
check(table.find(IDS, Market.top_buyer(77, "salt", IDS)) ~= nil, "the top buyer is one of the buyers")
check(Market.top_buyer(77, "salt", IDS) == Market.top_buyer(77, "salt", { "market", "anchor", "chucks" }), "the same day and water give the same buyer, whatever the order")
for d = 77, 137 do
    for _, water in { "salt", "fresh" } do
        local tops, seen = 0, {}
        for _, id in IDS do
            local level = Market.base_level(d, id, water :: any, IDS)
            if level == Market.HIGHEST then tops += 1 end
            seen[level] = true
            if level < 1 or level > 4 then tops = 99 end
        end
        if tops ~= 1 then check(false, "exactly one buyer a day is at HIGHEST for a water (day " .. d .. ")") end
    end
end
check(Market.base_level(77, Market.top_buyer(77, "salt", IDS), "salt", IDS) == Market.HIGHEST, "the top buyer is the one at HIGHEST")
local spread = {}
for d = 1, 400 do spread[Market.base_level(d, "anchor", "salt", IDS)] = true end
check(spread[1] and spread[2] and spread[3] and spread[4], "over time a buyer sees every level")
local w = Market.wanted(77, { "a", "b", "c", "d" })
check(#w == 2 and w[1] ~= w[2], "two different wanted species")
check(Market.wanted(77, { "a", "b", "c", "d" })[1] == w[1], "the same day gives the same answer")
check(#Market.wanted(77, { "a" }) == 1 and #Market.wanted(77, {}) == 0, "a short pool gives what it has")

-- wanted bonus
local wd = 2000
while not table.find(Market.wanted(wd, POOL), P) do wd += 1 end
local m2 = Market.new(nil, POOL, IDS)
check(m2:multiplier("anchor", P, "salt", wd) == Tuning.LEVEL_MULT[m2:level("anchor", "salt", wd)] * Tuning.WANTED_BONUS,
    "a wanted species pays the bonus on top of the level")
check(m2:reference(P, wd) == Tuning.WANTED_BONUS and m2:reference("a_bass", day) == 1.0, "the no-buyer rate is HIGH's, with the bonus")
local m3 = Market.new({ last_day = "x", sold = { ["anchor/salt"] = 900, ["anchor/fresh"] = "no", junk = 3, ["a/b/c"] = 2, ["chucks/salt"] = -4 } }, {}, IDS)
check(m3:state().last_day == 0 and m3:state().sold["anchor/salt"] == Tuning.SALES_MAX and m3:state().sold["anchor/fresh"] == nil
    and m3:state().sold.junk == nil and m3:state().sold["a/b/c"] == nil and m3:state().sold["chucks/salt"] == nil,
    "a damaged saved market is clamped and cleaned")
local copy = m:copy()
copy:sold_to("anchor", "salt")
check(m:state().sold["anchor/salt"] == nil, "a copy is separate")

-- a buyer on its own water is always HIGHEST there until sold down, and ordinary on the other
do
    local Tuning2 = require("reel_leonida/data/tuning")
    local ids, home = { "a", "b", "lake" }, { lake = "fresh" }
    local m = Market.new(nil, {}, ids, home)
    local all = true
    for d = 1, 40 do if m:level("lake", "fresh", d) ~= Market.HIGHEST then all = false end end
    check(all, "home water is HIGHEST every day")
    for _ = 1, Tuning2.SALES_PER_LEVEL do m:sold_to("lake", "fresh") end
    check(m:level("lake", "fresh", 0) == Market.HIGHEST - 1, "and selling there still walks it down")
    check(m:copy():level("lake", "fresh", 0) == Market.HIGHEST - 1, "a copy keeps the home water")
end
