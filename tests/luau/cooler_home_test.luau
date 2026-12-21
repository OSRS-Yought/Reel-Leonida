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
local seated, last, own = NONE, NONE, NONE
TEST.native["ENTITY::DOES_ENTITY_EXIST"] = function(e) return e ~= GONE end
TEST.native["ENTITY::IS_ENTITY_A_VEHICLE"] = function(e) return e ~= PED end
TEST.native["ENTITY::IS_ENTITY_A_MISSION_ENTITY"] = function(e) return kept[e] == true end
TEST.native["VEHICLE::IS_VEHICLE_STOLEN"] = function(e) return e == STOLEN end
TEST.native["PED::GET_VEHICLE_PED_IS_USING"] = function() return seated end
TEST.native["PLAYER::GET_PLAYERS_LAST_VEHICLE"] = function() return last end
TEST.native["PERSCHAR::_GET_PERSCHAR_VEHICLE"] = function() return own end

check(Home.owned(TRUCK) and not Home.owned(STOLEN) and not Home.owned(STREET) and not Home.owned(GONE)
    and not Home.owned(PED) and not Home.owned(NONE) and not Home.owned(nil), "owned = kept by the game and not stolen")
local veh, said = Home.find(PED)
check(veh == nil and said == "seated in: none, player's last: none, character's: none", "no vehicle anywhere")
seated, last, own = STOLEN, STREET, TRUCK
veh, said = Home.find(PED)
check(veh == TRUCK and said == "seated in: not the player's, player's last: not the player's, character's: owned",
    "a stolen or street car is passed over")
seated, last, own = NONE, TRUCK, GONE
veh, said = Home.find(PED)
check(veh == TRUCK and said == "seated in: none, player's last: owned, character's: none", "the last vehicle, when it is the player's")
TEST.native["PERSCHAR::_GET_PERSCHAR_VEHICLE"] = nil
check(Home.find(PED) == TRUCK, "a read this build lacks is skipped")
