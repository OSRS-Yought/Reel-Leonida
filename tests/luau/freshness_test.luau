-- Fresh, Good, Spoiled by game hours and place.
local Freshness = require("reel_leonida/inventory/freshness")

local f: any = {}
check(Freshness.grade(f) == 1 and Freshness.name(f) == "Fresh", "a landed fish is Fresh")
check(Freshness.pass(f, "loose", 0.5) == false and Freshness.grade(f) == 1, "half an hour loose: still Fresh")
check(Freshness.pass(f, "loose", 0.5) == true and Freshness.grade(f) == 2, "an hour loose: Good")
check(Freshness.pass(f, "loose", 1.9) == false and Freshness.grade(f) == 2, "not Spoiled before three hours")
check(Freshness.pass(f, "loose", 0.2) == true and Freshness.name(f) == "Spoiled", "three hours loose: Spoiled")
check(Freshness.pass(f, "cooler", 100) == false and f.spoil == 2, "Spoiled stays Spoiled")

local t: any = {}
Freshness.pass(t, "trunk", 8)
check(Freshness.grade(t) == 3, "eight hours in a trunk in one step: Spoiled")
local c: any = {}
Freshness.pass(c, "cooler", 7.9)
check(Freshness.grade(c) == 1, "on ice under eight hours: Fresh")
Freshness.pass(c, "cooler", 15.9)
check(Freshness.grade(c) == 2, "on ice under a day: Good")
Freshness.pass(c, "cooler", 0.3)
check(Freshness.grade(c) == 3, "a day on ice: Spoiled")

-- half the Fresh time loose, then the cooler: half the cooler's Fresh time is left
local m: any = {}
Freshness.pass(m, "loose", 0.5)
Freshness.pass(m, "cooler", 3.9)
check(Freshness.grade(m) == 1, "moved to ice in time")
Freshness.pass(m, "cooler", 0.2)
check(Freshness.grade(m) == 2, "and Good after the rest of it")

check(Freshness.pass({}, "loose", -1) == false and Freshness.pass({}, "nowhere" :: any, 5) == false, "no time, no place: nothing")
check(Freshness.grade({ spoil = "x" }) == 1 and Freshness.grade({ spoil = 0 / 0 }) == 1, "a bad number is Fresh")
local function at(d: number, h: number, m: number?) return { day = d, hour = h, minute = m } end
check(Freshness.hours_passed(nil, at(5, 3)) == 0, "no earlier reading")
check(Freshness.hours_passed(at(5, 3, 30), at(5, 6)) == 2.5, "inside a day")
check(Freshness.hours_passed(at(5, 6), at(5, 3)) == 0 and Freshness.hours_passed(at(6, 6), at(5, 9)) == 0, "a clock that went back")
check(Freshness.hours_passed(at(5, 22), at(6, 2)) == 4, "over midnight")
check(Freshness.hours_passed(at(5, 22), at(7, 2)) == 28, "two days on")
check(Freshness.hours_passed({ day = 372 + 31 + 30, hour = 23, month = 1, dom = 30 }, { day = 372 + 62 + 1, hour = 1, month = 2, dom = 1 }) == 2, "over a month's end")
