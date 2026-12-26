-- After a restart of the game: which run is this, and which vehicle is the player's own.
local Home = require("reel_leonida/game/cooler_home")

check(Home.restarted("5", nil) == nil and Home.restarted(nil, nil) == nil, "this run unknown: no answer yet")
check(Home.restarted("5", "5") == false, "the same run: a reload of the mod")
check(Home.restarted("5", "6") == true, "another run: the game was restarted")
check(Home.restarted(nil, "6") == true, "a save with no run in it counts as another run")

-- the plugin is asked until it answers
check(Home.session(0.5) == nil and TEST.emitted["reel_leonida.fish_carry.session"] == 1, "the plugin is asked")
local function asks() return TEST.emitted["reel_leonida.fish_carry.session"] end
local before = asks()
Home.session(0.2)
check(asks() == before, "not asked again within a second")
Home.session(1.0)
check(asks() == before + 1 and math.abs(Home.waited() - 1.7) < 1e-6, "asked again after a second")
for _, fn in TEST.subs["reel_leonida.fish_carry.session_is"] do fn({ started = 12 }) end
check(Home.session(0.1) == nil, "an answer that is not digits as text is not taken")
for _, fn in TEST.subs["reel_leonida.fish_carry.session_is"] do fn({ started = "133791234567890000" }) end
check(Home.session(0.1) == "133791234567890000", "the plugin's answer is this run")

-- the player's own vehicle: kept by the game and not stolen
local PED, NONE = string.rep("\1", 16), string.rep("\0", 16)
local TRUCK, STOLEN, STREET, GONE = string.rep("\2", 16), string.rep("\3", 16), string.rep("\4", 16), string.rep("\5", 16)
local kept = { [TRUCK] = true, [STOLEN] = true }
local seated, last, own_veh = NONE, NONE, NONE
TEST.native["ENTITY::DOES_ENTITY_EXIST"] = function(e) return e ~= GONE end
TEST.native["ENTITY::IS_ENTITY_A_VEHICLE"] = function(e) return e ~= PED end
TEST.native["ENTITY::IS_ENTITY_A_MISSION_ENTITY"] = function(e) return kept[e] == true end
TEST.native["VEHICLE::IS_VEHICLE_STOLEN"] = function(e) return e == STOLEN end
TEST.native["PED::GET_VEHICLE_PED_IS_USING"] = function() return seated end
TEST.native["PLAYER::GET_PLAYERS_LAST_VEHICLE"] = function() return last end
TEST.native["PERSCHAR::_GET_PERSCHAR_VEHICLE"] = function() return own_veh end

check(Home.owned(TRUCK) and not Home.owned(STOLEN) and not Home.owned(STREET) and not Home.owned(GONE)
    and not Home.owned(PED) and not Home.owned(NONE) and not Home.owned(nil), "owned = kept by the game and not stolen")
-- a hired ride is kept by the game and not stolen, but its driver is somebody else
local HIRED, DRIVER = string.rep("\7", 16), string.rep("\8", 16)
kept[HIRED] = true
local drivers = { [HIRED] = DRIVER, [TRUCK] = PED }
TEST.native["VEHICLE::GET_PED_IN_VEHICLE_SEAT"] = function(v, seat) check(seat == -1, "the driver's seat is asked"); return drivers[v] or NONE end
check(not Home.owned(HIRED, PED) and Home.driven_by_other(HIRED, PED), "a vehicle somebody else drives is not the player's")
check(Home.owned(TRUCK, PED) and not Home.driven_by_other(TRUCK, PED), "the player at the wheel of his own truck")
drivers[TRUCK] = nil
check(Home.owned(TRUCK, PED), "nobody at the wheel")
local BOAT = string.rep("\6", 16)
kept[BOAT] = true
local at = { [PED] = { 0, 0, 0 }, [TRUCK] = { 5, 0, 0 }, [BOAT] = { 2, 0, 0 } }
local around: { string } = {}
TEST.native["ENTITY::GET_ENTITY_COORDS"] = function(e) local p = at[e]; return p[1], p[2], p[3] end
TEST.native["PED::GET_PED_NEARBY_VEHICLES"] = function(_p, out) buffer.writeu32(out, 0, 0x20000); buffer.writeu32(out, 4, 1) end
vise.memory = { read = function(addr, n)
    check(addr == 0x100020000 + 0x28 and n == 512, "the list is read at +0x28 of the address the game gave")
    local b = buffer.create(n)
    for i, h in around do buffer.writestring(b, (i - 1) * 16, h) end
    return b
end }

local own, said = Home.find(PED)
check(#own == 0 and said == "seated in: none, player's last: none, character's: none, near by: 0, 0 owned", "no vehicle anywhere")
seated, last, own_veh = STOLEN, STREET, TRUCK
own, said = Home.find(PED)
check(#own == 1 and own[1] == TRUCK and said == "seated in: not the player's, player's last: not the player's, character's: owned, near by: 0, 0 owned",
    "a stolen or street car is passed over")
seated, last, own_veh = NONE, NONE, NONE
around = { STREET, TRUCK, STOLEN, BOAT }
own, said = Home.find(PED)
check(#own == 2 and own[1] == BOAT and own[2] == TRUCK and said == "seated in: none, player's last: none, character's: none, near by: 4, 2 owned",
    "with no direct answer the vehicles around the player are gone through, nearest first")
around = { HIRED, TRUCK }
at[HIRED] = { 1, 0, 0 }
seated = HIRED
own, said = Home.find(PED)
check(#own == 1 and own[1] == TRUCK and said == "seated in: somebody else drives it, player's last: none, character's: none, near by: 2, 1 owned",
    "a hired ride is passed over, seated in it or standing by")
seated = NONE
TEST.native["PED::GET_PED_NEARBY_VEHICLES"] = nil
check(#(Home.find(PED)) == 0, "a read this build lacks is skipped")
