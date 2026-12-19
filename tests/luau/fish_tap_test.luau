-- Logic test for the Luau side of fish-tap, run outside the game by tests/luau/run.py
-- with a stand-in `vise` table. Checks the event listener, the handle rebuild and the
-- weight fallback.

local FishTap = require("reel_leonida/catch/fish_tap")
local Weight = require("reel_leonida/catch/weight")

local failed = 0
local function check(cond: boolean, what: string)
    if not cond then failed += 1; print("FAIL " .. what) end
end

local PERMIT = "0x8D8BB9C60CC63D76"

-- no plugin: absent, and weights are estimates inside the species range
FishTap.start()
FishTap.update(0.1, true)
check(not FishTap.present(), "absent before any status")
check(TEST.emitted["reel_leonida.fish_tap.query"] == 1, "asks the plugin if it is there")
check(TEST.last["reel_leonida.fish_tap.arm"] == 3000, "arms with a lease while wanted")
local w = Weight.resolve(string.rep("\1", 16), PERMIT, { hour = 12, random = function() return 1 end })
check(w ~= nil and w.source == "estimated", "falls back to an estimate")
check(w ~= nil and math.abs(w.weight_lb - (6 + 24 * 0.5)) < 1e-9, "midday roll tops out at 50% of range")
local hot = Weight.roll(PERMIT, { in_hotspot = true, random = function() return 0 end })
check(hot ~= nil and math.abs(hot.weight_lb - (6 + 24 * 0.75)) < 1e-9, "hotspot roll starts at 75%")
local dusk = Weight.roll(PERMIT, { hour = 18, random = function() return 1 end })
check(dusk ~= nil and math.abs(dusk.weight_lb - (6 + 24 * 0.9)) < 1e-9, "dusk roll tops out at 90%")
check(Weight.roll("0x0000000000000001", nil) == nil, "unknown species gives no estimate")
check(Weight.resolve(string.rep("\1", 16), nil, nil) == nil, "no model and no plugin gives nil")

-- plugin answers
TEST.fire("reel_leonida.fish_tap.status", { plugin = "fish-tap", version = "0.1.0", state = "armed", reason = "ok" })
check(FishTap.present() and FishTap.active(), "present and active after status")

-- a catch: permit, 16 lb 1 oz
TEST.fire("reel_leonida.fish_tap.catch", {
    seq = 1, arg_count = 4, shape_ok = true, weight_lb = 16.0625, size_class = "0xDEADBEEF",
    handle_lo = "0xAABBCCDD00112233", handle_hi = "0x0000000000000042",
    args = { "0xAABBCCDD00112233", "0x0000000000000042", "0x00000000DEADBEEF", "0x0000000041808000" },
})
local handle = "\x33\x22\x11\x00\xDD\xCC\xBB\xAA\x42\0\0\0\0\0\0\0"
local other = Weight.resolve(string.rep("\2", 16), PERMIT, { hour = 12 })
check(other ~= nil and other.source == "estimated", "a different fish does not get this weight")
local exact = Weight.resolve(handle, PERMIT, { hour = 12 })
check(exact ~= nil and exact.source == "game", "the caught fish gets the game's weight")
check(exact ~= nil and exact.weight_oz == 257 and exact.size_class == "0xDEADBEEF", "16 lb 1 oz is 257 oz")
local again = Weight.resolve(handle, PERMIT, { hour = 12 })
check(again ~= nil and again.source == "estimated", "a weight is handed out once")

-- malformed events do not throw and do not produce a game weight
TEST.fire("reel_leonida.fish_tap.catch", { handle_lo = "junk", weight_lb = "x" })
TEST.fire("reel_leonida.fish_tap.catch", nil)
TEST.fire("reel_leonida.fish_tap.status", "nonsense")
check(FishTap.present(), "bad events are ignored")

-- rod away: lease ended at once
FishTap.update(0.1, false)
check(TEST.last["reel_leonida.fish_tap.arm"] == 0, "ends the lease when weights are not wanted")

-- plugin goes quiet: absent again
for _ = 1, 400 do FishTap.update(0.1, false) end
check(not FishTap.present(), "absent after the plugin stops answering")

print(if failed == 0 then "all fish-tap Luau tests passed" else failed .. " check(s) failed")
if failed > 0 then error("tests failed") end
