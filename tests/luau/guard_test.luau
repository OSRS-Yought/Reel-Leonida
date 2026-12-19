-- Guarded calls: a failure is logged once, switches that one feature off, never raises.
local Guard = require("reel_leonida/game/guard")
local calls = 0
local function boom() calls += 1; error("nope") end
check(Guard.try("demo", boom) == nil, "a failing call returns nil")
check(Guard.try("demo", boom) == nil and calls == 1, "a failed feature is not called again")
check(Guard.off("demo") and not Guard.off("other"), "off() reports the failed feature only")
check(TEST.log_count("now off: demo") == 1, "the failure is logged once")
local a, b = Guard.try("fine", function(x) return x, x * 2 end, 4)
check(a == 4 and b == 8, "results pass through")

-- natives go the same way
TEST.native["DEMO::ADD"] = function(x, y) return x + y end
check(Guard.call("DEMO::ADD", "i32,i32->i32", 2, 3) == 5, "a native's result passes through")
check(Guard.call("DEMO::MISSING", "->i32") == nil and Guard.off("DEMO::MISSING"), "a missing native is off")
check(TEST.log_count("[reel] game call failed and is now off: DEMO::MISSING") == 1, "with the plan's log line")

-- the fishing adapter removes a fish with a pointer to the handle, and checks it went
local Fishing = require("reel_leonida/game/fishing")
local FISH = string.rep("\2", 16)
local alive, deleted_with = true, nil
TEST.native["ENTITY::DOES_ENTITY_EXIST"] = function(_h) return alive end
TEST.native["ENTITY::DELETE_ENTITY"] = function(buf) deleted_with = buf; alive = false end
check(Fishing.remove_fish(FISH) == true, "remove_fish reports the fish gone")
check(typeof(deleted_with) == "buffer" and buffer.tostring(deleted_with) == FISH, "DELETE_ENTITY gets the handle as 16 bytes")
alive = false
check(Fishing.remove_fish(FISH) == true and Fishing.exists(FISH) == false, "a fish already gone counts as removed")
check(Fishing.remove_fish("short") == false, "a bad handle is refused")
alive = true
TEST.native["ENTITY::DELETE_ENTITY"] = nil
check(Fishing.remove_fish(FISH) == false, "a delete the game refuses is a failure")
check(Fishing.remove_fish(FISH) == false, "and stays one")

local ROD, TACKLE = string.rep("\3", 16), string.rep("\4", 16)
TEST.native["WEAPON::GET_CURRENT_PED_WEAPON_ENTITY_INDEX"] = function() return ROD end
TEST.native["OBJECT::_GET_FISHING_TACKLE_ENTITY"] = function() return TACKLE end
TEST.native["ENTITY::GET_ENTITY_MODEL"] = function() return "0xbcb496219ffa23df" end
check(Fishing.lure_model(string.rep("\1", 16)) == "0xBCB496219FFA23DF", "lure model is upper-case ID text")
