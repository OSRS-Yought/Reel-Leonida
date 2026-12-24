-- Where an auto-placed cooler is set down: flat, clear, with ground under its whole footprint.
local Spot = require("reel_leonida/game/cooler_spot")

-- the player stands at 0,0 with feet at height 10, facing +y (so the right is +x)
local function flat(x: number, y: number): (number?, number?) return 10.0, 1.0 end
local function open(x: number, y: number, z: number): boolean return true end

local s = Spot.pick(flat, open, 0, 0, 10, 0, 1)
check(s ~= nil and math.abs(s.x - 1.0) < 1e-6 and math.abs(s.y) < 1e-6 and math.abs(s.z - 10) < 1e-6,
    "open flat ground: a metre to the player's right")

-- a pier whose edge runs 1.1 m to the right: the footprint there would hang over the water
local function pier(x: number, y: number): (number?, number?)
    if x > 1.1 then return nil, nil end
    return 10.0, 1.0
end
s = Spot.pick(pier, open, 0, 0, 10, 0, 1)
check(s ~= nil and s.x < 0, "a pier edge on the right: the cooler goes to the left")
check(s ~= nil and s.x + Spot.HALF <= 1.1, "and its whole footprint has ground under it")

-- a drop of 30 cm under one corner is not support
local function step(x: number, y: number): (number?, number?)
    if x > 1.2 then return 9.7, 1.0 end
    return 10.0, 1.0
end
s = Spot.pick(step, open, 0, 0, 10, 0, 1)
check(s ~= nil and s.x < 0, "a step under one corner: not there")

-- a slope steeper than the limit
local function slope(x: number, y: number): (number?, number?)
    if x > 0.3 then return 10.0, 0.8 end
    return 10.0, 1.0
end
s = Spot.pick(slope, open, 0, 0, 10, 0, 1)
check(s ~= nil and s.x < 0, "steep ground on the right: not there")

-- a wall between the player and the right side
local function wall(x: number, y: number, z: number): boolean return x < 0.5 end
s = Spot.pick(flat, wall, 0, 0, 10, 0, 1)
check(s ~= nil and s.x < 0, "a wall on the right: the cooler goes to the left")

-- ground far below or above the feet is another level
local function ledge(x: number, y: number): (number?, number?)
    if x > 0.4 then return 8.0, 1.0 end
    if x < -0.4 then return 11.5, 1.0 end
    return 10.0, 1.0
end
s = Spot.pick(ledge, open, 0, 0, 10, 0, 1)
check(s ~= nil and math.abs(s.x) < 0.31 and s.y > 0, "other levels left and right: ahead, on the player's level")

-- nowhere fits: no answer, and the reasons are told
local function none(x: number, y: number): (number?, number?) return nil, nil end
local got, why = Spot.pick(none, open, 0, 0, 10, 0, 1)
check(got == nil and type(why) == "string" and #why > 0, "no ground anywhere: no spot, with the reason")

-- answers that are not numbers do not pass
local function odd(x: number, y: number): (any, any) return 0 / 0, 1.0 end
check(Spot.pick(odd :: any, open, 0, 0, 10, 0, 1) == nil, "a height that is not a number is no ground")
