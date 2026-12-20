-- Fish records and the cooler.
local Fish = require("reel_leonida/inventory/fish")
local Cooler = require("reel_leonida/inventory/cooler")
local Tuning = require("reel_leonida/data/tuning")
local function permit(oz, source)
    return Fish.new({ species = "crf_permit_generic_m_00", oz = oz, source = source or "game",
        x = 1, y = 2, z = 3, day = 100, hour = 7, unix = 1797000000 })
end
check(Fish.weight_text(permit(257)) == "16 lb 1 oz", "pounds and ounces")
check(Fish.weight_text(permit(9)) == "9 oz", "under a pound")
check(Fish.weight_text(permit(80, "estimated")) == "≈ 5 lb 0 oz", "estimates are marked")
check(Fish.new({ species = "x", oz = 0, source = "game" }) == nil, "zero weight refused")
check(Fish.new({ species = "x", oz = 5, source = "guess" }) == nil, "unknown source refused")
check(Fish.new({ oz = 5, source = "game" }) == nil, "missing species refused")
check(Fish.new({ species = "x", oz = 0/0, source = "game" }) == nil, "a weight that is not a number refused")
check(permit(256.6).oz == 257, "ounces are rounded to a whole number")
local c = Cooler.new(2)
check(c:add(permit(257)) and c:add(permit(252)), "two fit")
local ok, why = c:add(permit(238))
check(ok == false and why == "full" and c:count() == 2, "a full cooler refuses and keeps its fish")
check(c:remove(1).oz == 257 and c:list()[1].oz == 252 and c:free() == 1, "remove keeps order")
check(c:remove(9) == nil, "a bad index removes nothing")
check(c.capacity == 2, "capacity is readable")
local listed = c:list()
table.insert(listed, (permit(1)))
check(c:count() == 1, "list() is a copy")
local from_save = Cooler.new(1, { (permit(10)), (permit(20)) })
check(from_save:count() == 2 and from_save:free() == 0, "a saved cooler over capacity keeps every fish")
check(Tuning.COOLER_CAPACITY == 12 and Tuning.SALES_PER_LEVEL == 8 and Tuning.LEVEL_MULT[4] == 1.25, "tuning has the plan's numbers")

-- hold_pose: the game's dead-fish-in-hand clip for a species
local HoldPose = require("reel_leonida/data/hold_pose")
local Species2 = require("reel_leonida/data/species")
check(HoldPose.dict("crf_mackerel_spanishatlantic_m_00") == "gameplay@sports@fishing@shore@unhook@fish_med@mackerel@idle_dead",
    "the mackerel's pose dictionary")
check(HoldPose.size("crf_tarpon_atlantic_m_00") == "fish_lrg" and HoldPose.size("crf_bluegill_generic_m_00") == "fish_sml",
    "the game's size word")
check(HoldPose.dict("crf_shark_bull_m_00") == nil and HoldPose.size("nope") == nil, "no pose for a species without one")
local posed = 0
for _, sp in Species2.list do
    if HoldPose.dict(sp.model) then posed += 1 end
end
check(posed == 34, "34 roster species have a pose: " .. posed)
