-- reel_leonida_session_probe.luau: RESEARCH TOOL, not part of the mod. Read-only.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- Three small checks for one play session (project notes: plans/next-session-test-list.md):
--   Num 2  the vehicle under the player, or within 4 m in front: can it have a storage
--          inventory, what is its inventory id, does it have prop storage (a boat's "trunk")
--   Num 4  how many attachment slots the stock fishing rod item has
--   Num 8  on/off: every ped the game creates through VISE's hooked create calls is logged
--          (source, model, place), to see where the fish on a cast come from
-- Signatures: VISE 0.9.5 docs/re-shards (sweep-veh-obj-systems, sweep-ped-entity-player); the
-- slot count is called the way the game's own trunk script calls it (item hash, 0).
-- All log lines start with [reel-probe]. Changes nothing in the game.
local ROD_ITEM = 0xCCCA787D   -- weaponspec_sports_fishingrod_default
local function say(s: string) vise.log("[reel-probe] " .. s) end
local function call(name: string, sig: string, ...: any): ...any
    local r = table.pack(pcall(vise.native.call, name, sig, ...))
    if not r[1] then return nil end
    return table.unpack(r, 2, r.n)
end
local function pressed(key: string): boolean
    return select(2, pcall(vise.input.just_pressed, key)) == true
end
local NONE = string.rep("\0", 16)

local function ray(x1: number, y1: number, z1: number, x2: number, y2: number, z2: number, skip: string): string?
    local id = call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32",
        x1, y1, z1, x2, y2, z2, 2, skip, 7)
    if type(id) ~= "number" then return nil end
    local hit, at, normal, ent = buffer.create(16), buffer.create(32), buffer.create(32), buffer.create(32)
    call("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", id, hit, at, normal, ent, false)
    if buffer.readu32(hit, 0) == 0 then return nil end
    local e = buffer.readstring(ent, 0, 16)
    if e == NONE then return nil end
    if call("ENTITY::IS_ENTITY_A_VEHICLE", "h->b", e) ~= true then return nil end
    return e
end

local function vehicle_probe()
    local ped = call("PLAYER::PLAYER_PED_ID", "->h")
    if type(ped) ~= "string" then say("vehicle: no player") return end
    local x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    local fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", ped)
    if type(x) ~= "number" or type(fx) ~= "number" then say("vehicle: no position") return end
    local how = "under the player"
    local veh = ray(x, y, z + 0.5, x, y, z - 2.0, ped)
    if not veh then
        how = "in front of the player"
        veh = ray(x, y, z + 0.2, x + fx * 4.0, y + fy * 4.0, z + 0.2, ped)
    end
    if not veh then
        veh = ray(x, y, z - 0.4, x + fx * 4.0, y + fy * 4.0, z - 0.4, ped)
    end
    if not veh then say("vehicle: none under you or within 4 m in front (face it and stand closer)") return end
    local model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", veh)
    local boat = call("VEHICLE::IS_THIS_MODEL_A_BOAT", "u64->b", model)
    local can = call("INVENTORY::_INVENTORY_CAN_VEHICLE_HAVE_INVENTORY", "h->b", veh)
    local inv = call("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_VEHICLE", "h->i32", veh)
    local prop = call("OBJECT::_HAS_PROP_STORAGE", "h->b", veh)
    say(string.format("vehicle %s: model %s, a boat %s, can have an inventory %s, inventory id %s, prop storage %s",
        how, tostring(model), tostring(boat), tostring(can), tostring(inv), tostring(prop)))
end

local function rod_probe()
    local valid = call("ITEMDATABASE::_ITEMDATABASE_IS_KEY_VALID", "u32,i32->b", ROD_ITEM, 0)
    local slots = call("ITEMDATABASE::_ITEMDATABASE_GET_HAS_SLOT_COUNT", "u32,i32->u32", ROD_ITEM, 0)
    say(string.format("rod item 0x%08X: known to the game %s, attachment slots %s", ROD_ITEM, tostring(valid), tostring(slots)))
end

local spawns = 0
local function flat(v: any, depth: number): string
    if type(v) ~= "table" then return tostring(v) end
    if depth > 2 then return "{..}" end
    local t = {}
    for k, x in v do table.insert(t, tostring(k) .. "=" .. flat(x, depth + 1)) end
    table.sort(t)
    return "{" .. table.concat(t, ", ") .. "}"
end
local spawn_log, spawn_listening = false, false
local function spawn_toggle()
    spawn_log = not spawn_log
    if spawn_log and not spawn_listening then
        -- VISE only makes these events while someone listens, so listen from the first use
        spawn_listening = pcall(vise.events.on, "vise:ped_spawn", function(payload: any)
            if not spawn_log then return end
            spawns += 1
            if spawns <= 400 then say("ped spawn " .. spawns .. ": " .. string.sub(flat(payload, 0), 1, 400)) end
        end)
    end
    say(string.format("ped spawn log %s (listening %s, %d so far)", if spawn_log then "ON" else "OFF", tostring(spawn_listening), spawns))
end

vise.on_tick(function(_dt: number)
    if pressed("NUMPAD2") then vehicle_probe() end
    if pressed("NUMPAD4") then rod_probe() end
    if pressed("NUMPAD8") then spawn_toggle() end
end)
say("loaded: Num 2 vehicle storage, Num 4 rod slots, Num 8 ped spawn log on/off")
