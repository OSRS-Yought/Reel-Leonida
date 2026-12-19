-- The words on the catch card and in the cooler list.
local CatchCard = require("reel_leonida/ui/catch_card")
local CoolerList = require("reel_leonida/ui/cooler_list")
local Cooler = require("reel_leonida/inventory/cooler")
local Market = require("reel_leonida/economy/market")
local Fish = require("reel_leonida/inventory/fish")

local P = "crf_permit_generic_m_00"
local POOL = { P, "a", "b", "c" }
local day = 1000
while table.find(Market.wanted(day, POOL), P) do day += 1 end
local function fish(oz, source)
    return (Fish.new({ species = P, oz = oz, source = source or "game", x = 0, y = 0, z = 0, day = day, hour = 7, unix = 1 }))
end
local function filled(n)
    local list = {}
    for _ = 1, n do table.insert(list, fish(257)) end
    return Cooler.new(12, list)
end
local GAME = { weight_oz = 257, source = "game" }
local EST = { weight_oz = 242, source = "estimated" }

local t, b, p = CatchCard.text({ species_name = "Permit", weight = GAME, known = true, can_keep = true }, filled(3), 233)
check(t == "PERMIT" and b == "16 lb 1 oz · about $233 · Cooler 3/12" and p == "KEEP", "weighed, room: " .. b)
t, b, p = CatchCard.text({ species_name = "Permit", weight = EST, known = true, can_keep = true }, filled(3), 219)
check(b == "≈ 15 lb 2 oz · about $219 · Cooler 3/12" and p == "KEEP", "an estimate is marked: " .. b)
t, b, p = CatchCard.text({ species_name = "Permit", known = true, can_keep = false, reason = "not_weighed" }, filled(3), nil)
check(t == "PERMIT" and b == "Weighing…" and p == nil, "waiting for the weight")
t, b, p = CatchCard.text({ species_name = "Permit", weight = GAME, known = true, can_keep = false, reason = "full" }, filled(12), 233)
check(b == "16 lb 1 oz · Cooler 12/12" and p == "COOLER FULL", "cooler full: " .. b)
t, b, p = CatchCard.text({ species_name = "Unknown fish", known = false, can_keep = false, reason = "unknown_species" }, filled(0), nil)
check(t == "UNKNOWN FISH" and b == "Reel Leonida doesn't know this one yet." and p == nil, "unknown species")
t, b = CatchCard.kept(fish(257), filled(4))
check(t == "KEPT" and b == "Permit, 16 lb 1 oz · Cooler 4/12", "kept: " .. b)

local market = Market.new({ last_day = day, mult = {} }, POOL)
local rows = CoolerList.rows(Cooler.new(12), market, day)
check(CoolerList.title(Cooler.new(12)) == "COOLER 0/12", "the title counts the fish")
check(#rows == 2 and rows[1].text == "Empty. Catch something." and rows[1].enabled == false and rows[2].kind == "carry",
    "an empty cooler says so and can still be picked up")

market:sold("salt")
rows = CoolerList.rows(Cooler.new(12, { fish(257) }), market, day)
check(#rows == 3 and rows[1].kind == "fish" and rows[1].index == 1 and rows[1].text == "Permit · 16 lb 1 oz · $228 ▼",
    "a fish row with a down arrow: " .. rows[1].text)
check(rows[2].kind == "release" and rows[2].text == "RELEASE A FISH" and rows[2].enabled ~= false, "release row")
check(rows[3].kind == "carry" and rows[3].text == "PICK UP COOLER", "carry row")

-- the game's list takes 12 rows: nine fish, MORE FISH, RELEASE A FISH, PICK UP COOLER
local even = Market.new({ last_day = day, mult = {} }, POOL)
rows = CoolerList.rows(filled(12), even, day)
check(#rows == 12 and rows[9].index == 9 and rows[9].text == "Permit · 16 lb 1 oz · $233"
    and rows[10].kind == "more" and rows[11].kind == "release", "a full cooler shows nine fish and MORE FISH")
rows = CoolerList.rows(filled(12), even, day, 2)
check(#rows == 6 and rows[1].index == 10 and rows[3].index == 12 and rows[4].kind == "more", "page two has the last three")
rows = CoolerList.rows(filled(12), even, day, 3)
check(rows[1].index == 1, "the page after the last is the first")
rows = CoolerList.rows(filled(9), even, day)
check(#rows == 11 and rows[10].kind == "release", "nine fish fit one page")

rows = CoolerList.release_rows(Cooler.new(12, { fish(257), fish(100, "estimated") }))
check(#rows == 2 and rows[1].index == 1 and rows[2].text == "RELEASE Permit · ≈ 6 lb 4 oz",
    "release list names each fish: " .. rows[2].text)
check(#CoolerList.release_rows(filled(12)) == 10, "release list pages too")
rows = CoolerList.confirm_rows(fish(257))
check(#rows == 3 and rows[1].text == "RELEASE Permit, 16 lb 1 oz?" and rows[1].enabled == false and rows[2].kind == "yes"
    and rows[2].text == "YES" and rows[3].kind == "no" and rows[3].text == "NO", "release asks yes or no")
