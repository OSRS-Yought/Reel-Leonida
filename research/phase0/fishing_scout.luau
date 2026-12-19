-- fishing_scout.luau  |  Phase 0 of the fishing mod: READ-ONLY logger.
-- Changes nothing in the game. Writes lines starting with [fishscout] to vise.log.
-- Remove by deleting this file. Mark a moment (optional): F9 on keyboard.

local TAG = "[fishscout] "
local EVERY = 4            -- poll every 4th tick (~15 times a second at 60 fps)
local SPAWN_RADIUS = 60.0  -- log ped spawns this close to the player while a rod is out

local function log(s) vise.log(TAG .. s) end

local first = {}
local function call(name, sig, ...)
    if not first[name] then first[name] = true; log("first call: " .. name .. " " .. sig) end
    return pcall(vise.native.call, name, sig, ...)
end

local function hex(s)
    if type(s) ~= "string" then return tostring(s) end
    if s:match("^[%w%p ]*$") then return s end
    return (s:gsub(".", function(c) return string.format("%02x", string.byte(c)) end))
end

local function dump(v, depth)
    depth = depth or 0
    if type(v) ~= "table" then return hex(v) end
    if depth > 2 then return "{...}" end
    local parts = {}
    for k, x in pairs(v) do parts[#parts + 1] = tostring(k) .. "=" .. dump(x, depth + 1) end
    table.sort(parts)
    return "{" .. table.concat(parts, ", ") .. "}"
end

local function valid(h) return h ~= nil and vise.native.handle_valid(h) end

local function model_of(h)
    if not valid(h) then return nil end
    local ok, m = call("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
    return ok and tostring(m) or "?"
end

local function pos_of(h)
    local ok, x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, false)
    if ok and type(x) == "number" then return x, y, z end
    return nil
end

local buf = buffer.create(256)
local function out_call(name, ped)
    buffer.fill(buf, 0, 0)
    local ok, ret = call(name, "h,buf->b", ped, buf)
    if not ok then return "err" end
    return string.format("%s i=%d f=%.3f u2=%d", tostring(ret), buffer.readi32(buf, 0), buffer.readf32(buf, 0), buffer.readi32(buf, 4))
end

-- state we compare against, so the log only grows when something changes
local last = {}
local function changed(key, value, extra)
    value = tostring(value)
    if last[key] ~= value then
        log(key .. ": " .. (last[key] or "-") .. " -> " .. value .. (extra and ("  " .. extra) or ""))
        last[key] = value
    end
end

local player, px, py, pz = nil, 0, 0, 0
local held_fish = nil
local fish_seen = {}

-- one summary line per fish per stage (on the line, in hand): model, mass, health
local function fish_info(stage, fish)
    local key = stage .. ":" .. hex(fish)
    if fish_seen[key] then return end
    fish_seen[key] = true
    local _, mass = call("ENTITY::_GET_ENTITY_MASS", "h->f32", fish)
    local _, hp = call("ENTITY::GET_ENTITY_HEALTH", "h->i32", fish)
    local _, maxhp = call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", fish)
    -- length proxy: largest distance between any two bones of the fish (head to tail)
    local pts, nbones = {}, 0
    for i = 0, 40 do
        local okb, bx, by, bz = call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", fish, i)
        if not okb or type(bx) ~= "number" or (bx == 0 and by == 0 and bz == 0) then break end
        pts[#pts + 1] = { bx, by, bz }; nbones += 1
    end
    local len = 0
    for a = 1, #pts do for b = a + 1, #pts do
        local d = math.sqrt((pts[a][1] - pts[b][1]) ^ 2 + (pts[a][2] - pts[b][2]) ^ 2 + (pts[a][3] - pts[b][3]) ^ 2)
        if d > len then len = d end
    end end
    log(string.format("FISH %s: model=%s mass=%s health=%s/%s bones=%d span=%.4fm handle=%s", stage, tostring(model_of(fish)),
        tostring(mass), tostring(hp), tostring(maxhp), nbones, len, hex(fish)))
    -- every bone-to-bone distance from bone 0 and between neighbouring indices; rigid pairs don't change with pose
    local seg = {}
    for a = 2, #pts do
        local p, q = pts[a - 1], pts[a]
        seg[#seg + 1] = string.format("%.4f", math.sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2 + (p[3] - q[3]) ^ 2))
    end
    log("FISH " .. stage .. " seg: " .. table.concat(seg, " "))
    local from0 = {}
    for a = 2, #pts do
        local p, q = pts[1], pts[a]
        from0[#from0 + 1] = string.format("%.4f", math.sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2 + (p[3] - q[3]) ^ 2))
    end
    log("FISH " .. stage .. " from0: " .. table.concat(from0, " "))
end
local rod_out = false
local tick, marks = 0, 0

local function poll()
    local ok, ped = call("PLAYER::PLAYER_PED_ID", "->h")
    if not ok or not valid(ped) then return end
    player = ped
    local x, y, z = pos_of(ped)
    if x then px, py, pz = x, y, z end

    -- what's in hand: weapon entity, and whether it's a rod with tackle
    local okw, wep = call("WEAPON::GET_CURRENT_PED_WEAPON_ENTITY_INDEX", "h,i32->h", ped, 0)
    local wmodel = okw and model_of(wep) or nil
    changed("held_weapon_model", wmodel or "none")

    local tackle_model = "none"
    if okw and valid(wep) then
        local okt, tackle = call("OBJECT::_GET_FISHING_TACKLE_ENTITY", "h->h", wep)
        if okt and valid(tackle) then
            tackle_model = model_of(tackle) or "?"
            local oka, att = call("ENTITY::GET_ENTITY_ATTACHED_TO", "h->h", tackle)
            changed("tackle_attached_to", (oka and valid(att)) and (model_of(att) or "?") or "none")
            if oka and valid(att) then
                local _, isped = call("ENTITY::IS_ENTITY_A_PED", "h->b", att)
                if isped then fish_info("on_line", att) end
            end
        end
    end
    changed("tackle_model", tackle_model)
    rod_out = tackle_model ~= "none"

    -- the game's fishing task: hooked-fish state and reel input
    changed("hooked_fish_state", out_call("TASK::_GET_HOOKED_FISH_STATE", ped))

    -- anything carried in the hands (a landed fish, a stash bag, a cooler...)
    local okc, carried = call("PED::_GET_FIRST_ENTITY_PED_IS_CARRYING", "h->h", ped)
    if okc and valid(carried) then
        local _, isped = call("ENTITY::IS_ENTITY_A_PED", "h->b", carried)
        local _, cstate = call("ENTITY::GET_CARRIABLE_ENTITY_STATE", "h->u32", carried)
        local _, ctype = call("ENTITY::_GET_CARRIABLE_ENTITY_CARRY_TYPE", "h->i32", carried)
        changed("carrying", model_of(carried), string.format("ped=%s state=%s type=%s handle=%s",
            tostring(isped), tostring(cstate), tostring(ctype), hex(carried)))
        if isped then fish_info("in_hand", carried); held_fish = carried end
    else
        changed("carrying", "nothing")
        if held_fish then
            local _, exists = call("ENTITY::DOES_ENTITY_EXIST", "h->b", held_fish)
            local fx, fy, fz = nil, nil, nil
            if exists then fx, fy, fz = pos_of(held_fish) end
            log(string.format("FISH let go: still exists=%s%s", tostring(exists),
                fx and string.format(" at %.1f,%.1f,%.1f (%.1fm from player)", fx, fy, fz,
                    math.sqrt((fx - px) ^ 2 + (fy - py) ^ 2 + (fz - pz) ^ 2)) or ""))
            held_fish = nil
        end
    end

    local okm, money = call("PED::GET_PED_MONEY", "h->i32", ped)
    if okm then changed("ped_money", money) end
end

vise.events.on("vise:ped_spawn", function(p)
    if not rod_out then return end
    local x, y, z = nil, nil, nil
    if type(p) == "table" then
        x = p.x or (p.pos and p.pos.x) or (p.position and p.position.x)
        y = p.y or (p.pos and p.pos.y) or (p.position and p.position.y)
        z = p.z or (p.pos and p.pos.z) or (p.position and p.position.z)
    end
    if x and y then
        local d = math.sqrt((x - px) ^ 2 + (y - py) ^ 2 + ((z or pz) - pz) ^ 2)
        if d > SPAWN_RADIUS then return end
        log(string.format("ped spawn %.1fm away: %s", d, dump(p)))
    else
        log("ped spawn (no position in payload): " .. dump(p))
    end
end)

vise.on_tick(function(dt)
    tick += 1
    if vise.input.just_pressed("F9") then
        marks += 1
        log(string.format("===== MARK %d ===== at %.1f, %.1f, %.1f", marks, px, py, pz))
        if vise.gameui and vise.gameui.available and vise.gameui.available() then
            pcall(function() vise.gameui.notice("Fish scout mark " .. marks) end)
        end
    end
    if tick % EVERY == 0 then
        local ok, err = pcall(poll)
        if not ok then changed("poll_error", err) end
    end
end)

vise.on_unload(function() log("unloaded") end)
log("loaded (read-only). F9 = mark.")
