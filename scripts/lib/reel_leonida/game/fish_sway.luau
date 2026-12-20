-- reel_leonida/game/fish_sway: a carried fish hangs straight and swings as the player moves.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- A carried fish is a frozen pose. Two things are wrong with it as the game leaves it
-- (research/fish-carry-pick, in-game sweeps 2026-12-19 and 2026-12-20):
--   * every hold's carried pose folds the fish at the root of its tail (8 to 43 degrees,
--     Yought: "the fish is bent in the middle"). The turn that lines the tail up behind the
--     front again is worked out from the carried pose and added to the tail's first bones.
--   * a carried animal moves a little as its carrier walks and settles when he stops. A
--     damped spring driven by the fish's own acceleration turns the parts of the body that
--     hang free of the hand toward where they lag.
-- Both go through VISE's pose service as additive turns, sent again before they run out.
--
-- What that service needs in VISE 0.9.0, each found the hard way:
--   * the ped as its ADDRESS (the fish-carry plugin's "resolve"; a script handle finds nobody),
--   * the bone as its INDEX in the skeleton (a name is hashed and never matches),
--   * the turn in the bone's OWN axes (the service multiplies it on after the bone's turn).
-- The skeleton block is 0x30 bytes a bone, turn then position, the model-space block after
-- the local one (docs/re-deep/skeleton-pose-1.0.2.1.md). It is read ONCE per fish, and only
-- trusted when every bone in it is where the game itself says that bone is: a block read too
-- early holds rubbish, and a straightener fed rubbish turned tails 130 degrees.
--
-- pose.set costs about 2 ms a call, so few bones are driven, few calls are made a tick, and
-- a turn that has not changed is only sent again when it is about to run out.

local Guard = require("reel_leonida/game/guard")

local M = {}

local EV_RESOLVE = "reel_leonida.fish_carry.resolve"
local EV_RESOLVED = "reel_leonida.fish_carry.resolved"
local BONE_AT = "ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE"
local TO_LOCAL = "ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS"

local FREQ_MIN, FREQ_MAX = 0.7, 2.4 -- Hz
local DAMP = 0.3                    -- damping ratio: under 1 overshoots a little, then settles
local GAIN = 0.12                   -- radians of whole-chain bend per m/s2
local SWING_MAX = math.rad(40)
local FRONT = 0.6                   -- a short front (head and one spine bone) is stiffer than a tail
local GRIP = 0.11                   -- m: a hand this near a chain bone holds the chain there
local PER_CHAIN = 4
local PER_TICK = 3
local TTL = 0.5                     -- seconds a turn lasts in the pose service
local RESEND = 0.3                  -- an unchanged turn is sent again after this long
local SAME = math.rad(0.4)          -- a turn that moved less than this is unchanged
local MATCH = 0.08                  -- m: the skeleton read against the game's bone positions
local GIVE_UP = 2.0                 -- seconds of reads that do not match
M.STRAIGHTEN_MAX = math.rad(60)
M.STRAIGHTEN_MIN = math.rad(3)
M.FOLD_LIMIT = math.rad(70)         -- more than this is not a carried pose's fold

type V3 = { number }
type Chain = { bones: { number }, first: number, factor: number, freq: number, s: V3, sv: V3 }
type Sent = { x: number, y: number, z: number, at: number }

local call = Guard.call

local fish: string? = nil
local stage = 0 -- 0 none, 1 waiting for the address, 2 running, 3 given up on this fish
local ptr: string? = nil
local hi_half = ""
local chains: { Chain } = {}
local top_bone = 0
local array, posed = 0, 0
local rest: buffer? = nil
local seen = ""
local pos: { [number]: V3 } = {}
local fix: V3 = { 0, 0, 0 }
local bad = 0
local last_root: V3? = nil
local vel: V3 = { 0, 0, 0 }
local acc: V3 = { 0, 0, 0 }
local grip_t = 99
local turn = 0
local clock = 0
local sent: { [number]: Sent } = {}
local subscribed = false

local function log(text: string)
    vise.log("[reel] sway: " .. text)
end

local function valid(h: any): boolean
    return type(h) == "string" and vise.native.handle_valid(h)
end

local function bone_world(e: string, i: number): V3?
    local x, y, z = call(BONE_AT, "h,i32->v3", e, i)
    if type(x) == "number" and type(y) == "number" and type(z) == "number" then return { x, y, z } end
    return nil
end

local function to_model(e: string, x: number, y: number, z: number): V3?
    local lx, ly, lz = call(TO_LOCAL, "h,v3->v3", e, x, y, z)
    if type(lx) == "number" and type(ly) == "number" and type(lz) == "number" then return { lx, ly, lz } end
    return nil
end

local function bone_index(e: string, name: string): number
    local okh, h = pcall(vise.anim.hash, name)
    if not okh or type(h) ~= "number" then return -1 end
    if h >= 0x80000000 then h -= 0x100000000 end
    local idx = call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", e, h)
    return if type(idx) == "number" then idx else -1
end

local function named_chain(e: string, names: { string }): { number }
    local list: { number } = {}
    for _, name in names do
        local i = bone_index(e, name)
        if i >= 0 and i < 80 then
            table.insert(list, i)
            top_bone = math.max(top_bone, i)
        end
    end
    return list
end

local function halves(h: string): (string, string)
    local hb = buffer.fromstring(h)
    return string.format("0x%08x%08x", buffer.readu32(hb, 4), buffer.readu32(hb, 0)),
        string.format("0x%08x%08x", buffer.readu32(hb, 12), buffer.readu32(hb, 8))
end

-- The turn (axis times angle, radians, in the space the points are given in) that lines the
-- tail up behind the line from the head through the root, and the fold it found. The turn is
-- zero when the fold is too small to matter or too large to be a carried pose's fold.
function M.straighten(head: V3, root: V3, tail: V3): (V3, number)
    local fx, fy, fz = root[1] - head[1], root[2] - head[2], root[3] - head[3]
    local tx, ty, tz = tail[1] - root[1], tail[2] - root[2], tail[3] - root[3]
    local fl, tl = math.sqrt(fx * fx + fy * fy + fz * fz), math.sqrt(tx * tx + ty * ty + tz * tz)
    if not (fl > 0.005 and tl > 0.005) then return { 0, 0, 0 }, 0 end
    fx, fy, fz, tx, ty, tz = fx / fl, fy / fl, fz / fl, tx / tl, ty / tl, tz / tl
    -- t x f, scaled to the angle between them: turns the tail onto the line.
    local cx, cy, cz = ty * fz - tz * fy, tz * fx - tx * fz, tx * fy - ty * fx
    local sn = math.sqrt(cx * cx + cy * cy + cz * cz)
    local bent = math.atan2(sn, tx * fx + ty * fy + tz * fz)
    if bent ~= bent or sn < 0.0001 or bent < M.STRAIGHTEN_MIN or bent >= M.FOLD_LIMIT then return { 0, 0, 0 }, bent end
    local ang = math.min(bent, M.STRAIGHTEN_MAX)
    return { cx / sn * ang, cy / sn * ang, cz / sn * ang }, bent
end

-- A model-space turn `w` (axis times angle) as a quaternion in the axes of a bone whose
-- model-space turn is the quaternion q: v' = conj(q) v q.
function M.in_bone_axes(wx: number, wy: number, wz: number, qx: number, qy: number, qz: number, qw: number): { x: number, y: number, z: number, w: number }
    local tx, ty, tz = 2 * (wy * qz - wz * qy), 2 * (wz * qx - wx * qz), 2 * (wx * qy - wy * qx)
    local bx = wx + qw * tx + (ty * qz - tz * qy)
    local by = wy + qw * ty + (tz * qx - tx * qz)
    local bz = wz + qw * tz + (tx * qy - ty * qx)
    local ang = math.sqrt(bx * bx + by * by + bz * bz)
    if ang < 0.00001 then return { x = 0, y = 0, z = 0, w = 1 } end
    local sn = math.sin(ang / 2) / ang
    return { x = bx * sn, y = by * sn, z = bz * sn, w = math.cos(ang / 2) }
end

local function resolved(payload: any)
    if type(payload) ~= "table" or payload.hi ~= hi_half or stage ~= 1 then return end
    local why = tostring(payload.reason)
    if payload.ok == true and type(payload.ped) == "string" and type(payload.skeleton) == "string" then
        local okr, head = pcall(function() return vise.memory.read(payload.skeleton, 0x1DC) end)
        if okr and head then
            array = buffer.readu32(head, 0) + buffer.readu32(head, 4) * 4294967296
            posed = buffer.readu32(head, 0x1D8)
            if array > 0x10000 and posed > top_bone and posed < 400 then
                ptr = payload.ped
                stage = 2
                return
            end
            why = string.format("skeleton layout (posed %d, bones to %d)", posed, top_bone)
        else
            why = "skeleton unreadable"
        end
    end
    stage = 3
    log("off for this fish: " .. why)
end

-- Lets go of the fish: its pose is the game's own again.
function M.stop()
    local p = ptr
    if p then pcall(function() return vise.anim.pose.clear(p) end) end
    fish, ptr, stage, last_root = nil, nil, 0, nil
    rest, seen, bad = nil, "", 0
    fix = { 0, 0, 0 }
    grip_t = 99
    sent = {}
end

-- Where the hands hold: the ring of thumb and index finger of each hand, in the fish's model
-- space. A chain is held at the last of its bones that a ring is near.
local function find_grip(e: string, ped: string)
    local rings: { V3 } = {}
    for _, base in { 120, 328 } do
        local sx, sy, sz, n = 0, 0, 0, 0
        for _, i in { 0, 1, 2, 5, 6, 7, 8 } do
            local w = bone_world(ped, base + i)
            if w then sx, sy, sz, n = sx + w[1], sy + w[2], sz + w[3], n + 1 end
        end
        if n > 0 then
            local m = to_model(e, sx / n, sy / n, sz / n)
            if m then table.insert(rings, m) end
        end
    end
    for _, c in chains do
        c.first = 1
        for j, bone in c.bones do
            local q = pos[bone]
            for _, r in rings do
                if q and math.sqrt((q[1] - r[1]) ^ 2 + (q[2] - r[2]) ^ 2 + (q[3] - r[3]) ^ 2) < GRIP then c.first = j + 1 end
            end
        end
        -- The free part's length sets how fast it swings (a rod hung by one end: 2/3 of it).
        local free = 0
        for j = math.max(c.first, 2), #c.bones do
            local q0, q1 = pos[c.bones[j - 1]], pos[c.bones[j]]
            if q0 and q1 then free += math.sqrt((q1[1] - q0[1]) ^ 2 + (q1[2] - q0[2]) ^ 2 + (q1[3] - q0[3]) ^ 2) end
        end
        c.freq = math.clamp(math.sqrt(9.81 / math.max(0.02, free * 2 / 3)) / (2 * math.pi), FREQ_MIN, FREQ_MAX)
    end
end

local function start(e: string)
    M.stop()
    fish, top_bone = e, 0
    if not subscribed then
        subscribed = true
        vise.events.on(EV_RESOLVED, resolved)
    end
    local tail, front = {}, {}
    for n = 0, 15 do table.insert(tail, "skel_tail" .. n) end
    for n = 0, 15 do table.insert(front, "skel_spine" .. n) end
    for n = 0, 3 do table.insert(front, "skel_neck" .. n) end
    table.insert(front, "skel_head")
    chains = {
        { bones = named_chain(e, tail), first = 1, factor = 1, freq = 1.6, s = { 0, 0, 0 }, sv = { 0, 0, 0 } },
        { bones = named_chain(e, front), first = 1, factor = 1, freq = 1.6, s = { 0, 0, 0 }, sv = { 0, 0, 0 } },
    }
    if #chains[2].bones <= 3 then chains[2].factor = FRONT end
    local okp, avail = pcall(function() return vise.anim.pose.is_available() end)
    if #chains[1].bones + #chains[2].bones < 2 or not (okp and avail) then
        stage = 3
        log(string.format("off for this fish: %d tail and %d front bones, pose service %s", #chains[1].bones, #chains[2].bones, tostring(okp and avail)))
        return
    end
    local lo, hi = halves(e)
    hi_half, stage = hi, 1
    vise.events.emit(EV_RESOLVE, lo .. " " .. hi)
end

-- Reads the carried pose. True once it is in hand.
local function read_rest(e: string, dt: number): boolean
    local okr, block = pcall(function() return vise.memory.read(array + (posed + 1) * 0x30, (top_bone + 1) * 0x30) end)
    if not okr or not block then return false end
    -- The pose pass runs on other threads: two reads a tick apart must agree.
    local text = buffer.tostring(block)
    if text ~= seen then
        seen = text
        return false
    end
    local good = true
    local read_pos: { [number]: V3 } = {}
    for _, c in chains do
        for _, bone in c.bones do
            local o = bone * 0x30
            local q = { buffer.readf32(block, o + 16), buffer.readf32(block, o + 20), buffer.readf32(block, o + 24) }
            read_pos[bone] = q
            local w = bone_world(e, bone)
            local mm = if w then to_model(e, w[1], w[2], w[3]) else nil
            if not mm then good = false break end
            local d = (q[1] - mm[1]) ^ 2 + (q[2] - mm[2]) ^ 2 + (q[3] - mm[3]) ^ 2
            if d ~= d or d > MATCH ^ 2 then good = false break end
        end
        if not good then break end
    end
    if not good then
        seen = ""
        bad += dt
        if bad > GIVE_UP then
            stage = 3
            log("off for this fish: the skeleton read never matched it")
        end
        return false
    end
    rest, pos = block, read_pos
    local tb, fb = chains[1].bones, chains[2].bones
    if #tb >= 2 and #fb >= 1 then
        local bent
        fix, bent = M.straighten(pos[fb[#fb]], pos[tb[1]], pos[tb[math.min(3, #tb)]])
        log(string.format("on: tail folded %.0f deg, %s", math.deg(bent), if fix[1] ~= 0 or fix[2] ~= 0 or fix[3] ~= 0 then "straightened" else "left as it is"))
    else
        log("on")
    end
    return true
end

-- Call every tick with the fish in the player's hand, or nil when there is none (or when a
-- motion of the game's own is playing on it).
function M.step(dt: number, ped: string?, e: string?)
    if e == nil or ped == nil or not valid(e) then
        if fish then M.stop() end
        return
    end
    if e ~= fish then
        start(e)
        return
    end
    if stage ~= 2 then return end
    local p = ptr :: string
    dt = math.clamp(dt, 0.001, 0.05)
    clock += dt
    if rest == nil and not read_rest(e, dt) then return end
    local block = rest :: buffer

    -- Acceleration of the fish's root in the world, smoothed twice, then in model space.
    local root = bone_world(e, 0)
    if not root then return end
    local before = last_root
    last_root = root
    if before == nil then return end
    local k1, k2 = math.min(1, dt * 20), math.min(1, dt * 16)
    for i = 1, 3 do
        local v = (root[i] - before[i]) / dt
        local nv = vel[i] + (v - vel[i]) * k1
        local a = math.clamp((nv - vel[i]) / dt, -12, 12)
        vel[i] = nv
        acc[i] += (a - acc[i]) * k2
    end
    local m0 = to_model(e, root[1], root[2], root[3])
    local m1 = to_model(e, root[1] + acc[1], root[2] + acc[2], root[3] + acc[3])
    if not (m0 and m1) then return end
    grip_t += dt
    if grip_t > 1 then
        grip_t = 0
        find_grip(e, ped)
    end

    turn += 1
    local budget = PER_TICK
    local id = 0
    for ci, c in chains do
        local n = #c.bones - c.first + 1
        if n < 1 then continue end
        -- The chain's lag: a spring toward -gain * acceleration, in the fish's model space.
        local w = 2 * math.pi * c.freq
        local len = 0
        for i = 1, 3 do
            local drive = -GAIN * (m1[i] - m0[i])
            c.sv[i] += (-w * w * c.s[i] - 2 * DAMP * w * c.sv[i] + w * w * drive) * dt
            c.s[i] += c.sv[i] * dt
            len += c.s[i] ^ 2
        end
        len = math.sqrt(len)
        if len > SWING_MAX then
            for i = 1, 3 do c.s[i] *= SWING_MAX / len end
        end
        local s = c.s
        local m = math.min(n, PER_CHAIN)
        local total = m * (m + 1) / 2
        for k = 1, m do
            id += 1
            local j = c.first + math.floor((k - 1) * n / m)
            local jn = if k < m then c.first + math.floor(k * n / m) else #c.bones
            local bone = c.bones[j]
            -- u: along the chain toward its free end.
            local to, from = pos[c.bones[jn]], pos[bone]
            if jn == j then from = pos[c.bones[j - 1] or bone] end
            local ux, uy, uz = to[1] - from[1], to[2] - from[2], to[3] - from[3]
            local ul = math.sqrt(ux * ux + uy * uy + uz * uz)
            if ul < 0.0005 then continue end
            ux, uy, uz = ux / ul, uy / ul, uz / ul
            local share = c.factor * k / total
            -- Turn about u x s swings u toward s.
            local wx = (uy * s[3] - uz * s[2]) * share
            local wy = (uz * s[1] - ux * s[3]) * share
            local wz = (ux * s[2] - uy * s[1]) * share
            if ci == 1 and k <= 2 then
                local part = if m == 1 then 1 elseif k == 1 then 0.6 else 0.4
                wx, wy, wz = wx + fix[1] * part, wy + fix[2] * part, wz + fix[3] * part
            end
            -- Send it when it has changed or is about to run out; the bone longest unsent first.
            local was = sent[bone]
            local age = if was then clock - was.at else math.huge
            local moved = if was then math.sqrt((wx - was.x) ^ 2 + (wy - was.y) ^ 2 + (wz - was.z) ^ 2) else math.huge
            if age < RESEND and (moved < SAME or (id + turn) % 2 == 0) then continue end
            if budget <= 0 and (was == nil or age < RESEND) then continue end
            budget -= 1
            local o = bone * 0x30
            local q = M.in_bone_axes(wx, wy, wz, buffer.readf32(block, o), buffer.readf32(block, o + 4), buffer.readf32(block, o + 8), buffer.readf32(block, o + 12))
            sent[bone] = { x = wx, y = wy, z = wz, at = clock }
            pcall(function() return vise.anim.pose.set(p, bone, { rot = q, additive = true, weight = 1, ttl = TTL * 1000 }) end)
        end
    end
end

return M
