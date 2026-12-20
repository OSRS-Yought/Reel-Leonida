-- Which vehicles take the cooler.
local Vehicles = require("reel_leonida/data/vehicles")

local function joaat(s: string): number
    local h = 0
    for i = 1, #s do
        h = (h + string.byte(string.lower(s), i)) % 0x100000000
        h = (h + bit32.lshift(h, 10)) % 0x100000000
        h = bit32.bxor(h, bit32.rshift(h, 6))
    end
    h = (h + bit32.lshift(h, 3)) % 0x100000000
    h = bit32.bxor(h, bit32.rshift(h, 11))
    h = (h + bit32.lshift(h, 15)) % 0x100000000
    return h
end

assert(Vehicles.kind(joaat("blista2")) == "car", "a compact is a car")
assert(Vehicles.kind(joaat("bison")) == "bed", "a pickup has a bed")
assert(Vehicles.kind(joaat("burrito")) == "van", "a van")
assert(Vehicles.kind(joaat("forklift")) == "none", "no cooler on a forklift")
assert(Vehicles.kind(joaat("bmx")) == "none", "no cooler on a bicycle")
assert(Vehicles.kind(joaat("dinghy")) == "none", "a boat has no trunk")
assert(Vehicles.kind(0x12345678) == "car", "an unknown model is an ordinary car")
assert(Vehicles.kind(string.format("0x%016X", joaat("bmx"))) == "none", "a model read as hex text")
assert(Vehicles.kind(nil) == "car", "no model read")
local bikes = 0
for _ in Vehicles.NONE do bikes += 1 end
assert(bikes > 90, "the list is filled")
print("vehicles_test ok")
