-- Storing a carried fish in the cooler: where to stand, and the order of the steps.
local Store = require("reel_leonida/game/cooler_store")

local function near(a, b) return math.abs(a - b) < 1e-6 end

-- a cooler at the origin facing +y: stand 0.72 m behind it, 0.12 m to its left, face +y
local x, y, h = Store.spot(0, 0, 0, 1)
check(near(x, -0.12) and near(y, -0.72) and near(h, 0), "behind a north-facing cooler")
-- facing +x (east): behind is -x, the cooler's right is -y, so the person stands at +y
x, y, h = Store.spot(10, 20, 1, 0)
check(near(x, 10 - 0.72) and near(y, 20 + 0.12) and near(h, -math.pi / 2), "behind an east-facing cooler")
x, y, h = Store.spot(0, 0, 0, 3)
check(near(y, -0.72), "the forward vector's length does not matter")

local PED, BOX, FISH, RODH = string.rep("\1", 16), string.rep("\2", 16), string.rep("\3", 16), string.rep("\4", 16)
local pos = { [PED] = { 0, -3, 1 }, [BOX] = { 0, 0, 0 } }
local exists = { [FISH] = true, [BOX] = true }
local rod_out, log = false, {}
TEST.native["ENTITY::GET_ENTITY_COORDS"] = function(e) local p = pos[e]; return p[1], p[2], p[3] end
TEST.native["ENTITY::GET_ENTITY_FORWARD_VECTOR"] = function(_e) return 0, 1, 0 end
TEST.native["ENTITY::DOES_ENTITY_EXIST"] = function(e) return exists[e] == true end
TEST.native["WEAPON::GET_CURRENT_PED_WEAPON_ENTITY_INDEX"] = function(_p) return if rod_out then RODH else string.rep("\0", 16) end
TEST.native["WEAPON::SET_CURRENT_PED_WEAPON"] = function(_p, hash) table.insert(log, string.format("rod %08X", hash)); rod_out = true end
TEST.native["TASK::TASK_GO_TO_COORD_ANY_MEANS"] = function(_p, gx, gy) table.insert(log, string.format("walk %.2f %.2f", gx, gy)) end
TEST.native["TASK::CLEAR_PED_TASKS"] = function() table.insert(log, "clear") end
TEST.native["ENTITY::SET_ENTITY_COORDS_NO_OFFSET"] = function(e, sx, sy, sz) pos[e] = { sx, sy, sz }; table.insert(log, "settle") end
TEST.native["ENTITY::SET_ENTITY_HEADING"] = function(_e, a) table.insert(log, string.format("face %.2f", if a == 0 then 0 else a)) end
TEST.native["ENTITY::DELETE_ENTITY"] = function(buf) exists[buffer.tostring(buf)] = nil; table.insert(log, "delete") end
vise.anim = { play = function(e, _dict, clip) table.insert(log, clip .. (if e == RODH then " on rod" else "")); return { status = "playing" } end,
    stop = function(_e, _dict, clip) table.insert(log, "stop " .. clip); return true end }

pos[PED] = { 0, -9, 1 }
check(Store.begin(PED, BOX, FISH) == false and not Store.busy(), "a cooler out of reach is refused")
pos[PED] = { 0, -3, 1 }
check(Store.begin(PED, BOX, FISH) == true and Store.busy(), "a store begins")
check(#log == 1 and log[1] == "walk -0.12 -0.72", "no rod is taken out, only the walk: " .. table.concat(log, " | "))
check(Store.begin(PED, BOX, FISH) == false, "no second store while one runs")
pos[PED] = { 0, -2.5, 1 }
check(Store.tick(0.5) == nil and #log == 1, "nothing plays while walking")
pos[PED] = { -0.1, -0.7, 1 }
check(Store.tick(0.1) == nil, "arriving is not yet stored")
check(table.concat(log, " | ", 2) == "clear | settle | face 0.00 | grab_pole_jason | grab_pole_fish | grab_pole_cooler_beer",
    "on arrival: settle, then the three parts without the rod: " .. table.concat(log, " | ", 2))
check(Store.tick(1.5) == nil and exists[FISH], "the fish is still there while the lid is open")
check(Store.tick(0.4) == "stored" and not exists[FISH], "the fish goes once the lid has closed")
check(Store.tick(0.2) == "done" and not Store.busy(), "and ends once the lid is shut")
check(log[#log] == "stop grab_pole_jason", "the person's clip is blended out: " .. log[#log])

-- with a rod in hand the whole scene plays, the rod's part too
log = {}
exists[FISH] = true
pos[PED] = { 0, -3, 1 }
rod_out = true
check(Store.begin(PED, BOX, FISH) and log[1] == "walk -0.12 -0.72", "a store with the rod in hand begins")
pos[PED] = { -0.1, -0.7, 1 }
Store.tick(0.1)
check(log[5] == "grab_pole_fishing_rod on rod" and log[6] == "grab_pole_jason", "the rod's clip plays with the person's: " .. table.concat(log, " | "))
check(Store.tick(2.3) == "stored", "the fish goes at the same moment")
check(Store.tick(0.3) == nil and Store.busy(), "the rod is taken up again")
check(Store.tick(2.0) == "done" and not Store.busy(), "and the scene ends")
check(log[#log] ~= "stop grab_pole_jason", "which is left to finish by itself")

-- a walk that never arrives settles after 5 s
log = {}
exists[FISH] = true
pos[PED] = { 0, -3, 1 }
check(Store.begin(PED, BOX, FISH) and log[1] == "walk -0.12 -0.72", "another store begins")
local walking = true
for i = 1, 49 do
    pos[PED] = { 0, -3 + i * 0.03, 1 }
    walking = walking and Store.tick(0.1) == nil
end
check(walking and #log == 1, "still walking")
pos[PED] = { 0, -1.5, 1 }
Store.tick(0.2)
check(log[2] == "clear" and log[3] == "settle", "settles anyway after five seconds")
Store.cancel()
check(not Store.busy() and exists[FISH], "cancel leaves the fish")

-- the fish vanishing on the way ends the store
check(Store.begin(PED, BOX, FISH), "begin again")
exists[FISH] = nil
check(Store.tick(0.1) == "failed" and not Store.busy(), "a lost fish fails the store")

-- a walk that never starts (the spot is a step away) counts as arrived after a moment
log = {}
exists[FISH] = true
pos[PED] = { 0, -1.0, 1 }
check(Store.begin(PED, BOX, FISH), "begin a step away")
check(Store.tick(0.3) == nil and #log == 1, "standing still, not yet")
Store.tick(0.2)
check(log[2] == "clear" and log[3] == "settle", "standing still counts as arrived: " .. table.concat(log, " | "))
Store.cancel()

-- a player in front of the cooler: the cooler is turned so its back is to them
log = {}
exists[FISH] = true
pos[PED] = { 0, 3, 1 }
check(Store.begin(PED, BOX, FISH), "begin from in front of the cooler")
check(log[1] == "face 3.14" or log[1] == "face -3.14", "the cooler is turned: " .. table.concat(log, " | "))
check(log[2] == "walk 0.12 0.72", "and the walk goes to the player's side: " .. tostring(log[2]))
Store.cancel()
