-- Taking a fish out of the cooler: where to stand, and the order of the steps.
local Take = require("reel_leonida/game/cooler_take")

local function near(a, b) return math.abs(a - b) < 1e-6 end

-- a cooler at the origin facing +y: stand 0.52 m in front of it, facing it (south)
local x, y, h = Take.spot(0, 0, 0, 1)
check(near(x, 0) and near(y, 0.52) and near(math.abs(h), math.pi), "in front of a north-facing cooler, facing it")
x, y, h = Take.spot(10, 20, 1, 0)
check(near(x, 10.52) and near(y, 20) and near(h, math.pi / 2), "in front of an east-facing cooler, facing west")

local PED, BOX = string.rep("\1", 16), string.rep("\2", 16)
local pos = { [PED] = { 0, 3, 1 }, [BOX] = { 0, 0, 0 } }
local exists = { [BOX] = true }
local log = {}
TEST.native["ENTITY::GET_ENTITY_COORDS"] = function(e) local p = pos[e]; return p[1], p[2], p[3] end
TEST.native["ENTITY::GET_ENTITY_FORWARD_VECTOR"] = function(_e) return 0, 1, 0 end
TEST.native["ENTITY::DOES_ENTITY_EXIST"] = function(e) return exists[e] == true end
TEST.native["TASK::TASK_GO_TO_COORD_ANY_MEANS"] = function(_p, gx, gy) table.insert(log, string.format("walk %.2f %.2f", gx, gy)) end
TEST.native["TASK::CLEAR_PED_TASKS"] = function() table.insert(log, "clear") end
TEST.native["ENTITY::SET_ENTITY_COORDS_NO_OFFSET"] = function(e, sx, sy, sz) pos[e] = { sx, sy, sz }; table.insert(log, "settle") end
TEST.native["ENTITY::SET_ENTITY_HEADING"] = function() table.insert(log, "face") end
vise.anim = {
    play = function(_e, _dict, clip) table.insert(log, clip); return { status = "playing" } end,
    stop = function(_e, _dict, clip) table.insert(log, "stop " .. clip); return true end,
}

pos[PED] = { 0, 9, 1 }
check(Take.begin(PED, BOX) == false and not Take.busy(), "a cooler out of reach is refused")
pos[PED] = { 0, 3, 1 }
check(Take.begin(PED, BOX) and Take.busy() and log[1] == "walk 0.00 0.52", "the walk begins: " .. table.concat(log, " | "))
check(Take.begin(PED, BOX) == false, "no second take-out while one runs")
pos[PED] = { 0, 2.5, 1 }
check(Take.tick(0.5) == nil and #log == 1, "nothing plays while walking")
pos[PED] = { 0.05, 0.55, 1 }
check(Take.tick(0.1) == nil, "arriving")
check(table.concat(log, " | ", 2) == "clear | settle | face | rf_base | rf_base_coolbox", "on arrival: settle, person and lid: " .. table.concat(log, " | ", 2))
check(Take.tick(0.7) == nil, "the hand is on its way down")
check(Take.tick(0.2) == "reach", "the hand is in the cooler")
check(Take.tick(0.5) == nil and Take.busy(), "the lid shuts")
check(Take.tick(0.3) == "done" and not Take.busy() and log[#log] == "stop rf_base", "ended before the drink is lifted")

-- the cooler vanishing on the way ends it
pos[PED] = { 0, 3, 1 }
check(Take.begin(PED, BOX), "begin again")
exists[BOX] = nil
check(Take.tick(0.1) == "failed" and not Take.busy(), "a vanished cooler fails")

-- a walk that never starts counts as arrived after a moment
exists[BOX] = true
log = {}
pos[PED] = { 0, 0.9, 1 }
check(Take.begin(PED, BOX), "begin a step away")
check(Take.tick(0.3) == nil and #log == 1, "standing still, not yet")
Take.tick(0.2)
check(log[2] == "clear" and log[3] == "settle", "standing still counts as arrived")
Take.cancel()

-- a player on the cooler's other side: the cooler is turned to them, the spot is on their side
log = {}
pos[PED] = { 0, -3, 1 }
check(Take.begin(PED, BOX), "begin from behind the cooler")
check(log[1] == "face" and log[2] == "walk 0.00 -0.52", "the cooler turns, the walk goes to the player's side: " .. table.concat(log, " | "))
-- stuck far from the spot: no jump onto it
local stuck
for _ = 1, 60 do stuck = Take.tick(0.1) or stuck end
check(stuck == "failed" and not Take.busy() and not table.find(log, "settle"), "no jump onto a spot that was never reached")
