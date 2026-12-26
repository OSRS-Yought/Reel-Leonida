-- Who is a fish buyer, and when their SELL FISH row exists.
local Buyers = require("reel_leonida/game/buyers")
local SellPoints = require("reel_leonida/data/sell_points")

local CLERK, LOCAL, FAR_CLERK, ME = "clerk", "local", "far", "me"
local models = { [CLERK] = "0x76b312e007e2f9a3", [LOCAL] = "0XE4E40736E366D491", [FAR_CLERK] = "0X76B312E007E2F9A3" }
local at = { [CLERK] = { -2140, -5538, 5 }, [LOCAL] = { -2141, -5538, 5 }, [FAR_CLERK] = { -2144.89 + 16, -5538.42, 5.02 } }
local focus: string? = nil
local log, pressed = {}, false
local b = Buyers.new(SellPoints.list, {
    focus = function(_p) return focus end,
    model = function(e) return models[e] end,
    pos = function(e) local p = at[e]; return p[1], p[2], p[3] end,
    row_add = function(e, text) table.insert(log, "add " .. e .. " " .. text); return { e } end,
    row_pressed = function(_h) local was = pressed; pressed = false; return was end,
    row_remove = function(h) table.insert(log, "remove " .. h[1]) end,
})

check(b:point_for(CLERK) ~= nil and b:point_for(CLERK).id == "chucks", "the clerk's model near the spot is the buyer, whatever the letter case")
check(b:point_for(LOCAL) == nil, "another person at the same place is not")
check(b:point_for(FAR_CLERK) == nil, "the same model 16 m from the spot is not")

check(b:tick(0.1, ME, false) == nil and #log == 0, "no row while facing no one")
focus = LOCAL
check(b:tick(0.1, ME, false) == nil and #log == 0, "no row on someone who is not a buyer")
focus = CLERK
check(b:tick(0.1, ME, false) == nil and log[1] == "add clerk SELL FISH", "facing the buyer adds the row")
b:tick(0.1, ME, false)
check(#log == 1, "and only once")
pressed = true
local p = b:tick(0.1, ME, false)
check(p ~= nil and p.id == "chucks", "a press names the sell point")
check(b:tick(0.1, ME, false) == nil, "one press, one sale")

-- looking away: the row stays a while (the focus menu is still up), then goes
focus = nil
b:tick(5.0, ME, false)
check(#log == 1, "still there after five seconds")
pressed = true
check(b:tick(0.5, ME, false) ~= nil, "and still reads a press")
b:tick(6.0, ME, false)
check(log[2] == "remove clerk", "gone after the grace time")

-- a mission takes the row away at once
focus = CLERK
b:tick(0.1, ME, false)
check(log[3] == "add clerk SELL FISH", "back when faced again")
check(b:tick(0.1, ME, true) == nil and log[4] == "remove clerk", "a mission removes it")
b:tick(0.1, ME, false)
b:cleanup()
check(log[#log] == "remove clerk", "cleanup removes it")

-- a place with two people: either one is its buyer
models.sam1, models.sam2 = "0X02B0B23DA28F4F6B", "0X8B7E5342261BC610"
at.sam1, at.sam2 = { -2445.7, 4224.3, 23.6 }, { -2447.0, 4215.5, 23.6 }
check(b:point_for("sam1") ~= nil and b:point_for("sam1").id == "anakala_sams"
    and b:point_for("sam2") ~= nil and b:point_for("sam2").id == "anakala_sams", "both people at a two-person place buy for it")
