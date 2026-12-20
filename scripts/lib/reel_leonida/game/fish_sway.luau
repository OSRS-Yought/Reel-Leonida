-- reel_leonida/game/fish_sway: a carried fish hangs straight and swings as the player moves.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- A carried fish is a frozen pose. Two things are wrong with it as the game leaves it
-- (research/fish-carry-pick, in-game sweeps 2026-12-19 and 2026-12-20):
--   * every hold's carried pose bends the fish (Yought: "the fish is bent in the middle").
--     It is not one fold: the mackerel's first tail bone was kinked 19 degrees one way and
--     the next bent back, a zigzag behind the hand. A fish's own pose has every spine and
--     tail joint on one line, so each bone is turned until its stretch of the body lies on
--     the line the middle of the body points along.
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
local PER_CHAIN = 2                 -- bones of a chain that swing
local SEND_EVERY = 2                -- ticks between pose calls (one call at a time: they are costly)
local TTL = 60.0                    -- seconds a turn lasts in the pose service
local RESEND = 50.0                 -- an unchanged turn is sent again after this long
-- A pose call measured 9 ms in game (2026-12-20), so a swing sent every other tick cost
-- frames all the time a fish was held. Off until a pose call is cheap; the unbending is a
-- handful of calls per fish.
local SWING = false
local SAME = math.rad(0.7)          -- a turn that moved less than this is unchanged
local MATCH = 0.08                  -- m: the skeleton read against the game's bone positions
local GIVE_UP = 1.0                 -- seconds of reads that do not match before asking again
local ASKS = 6                      -- times the fish's address is asked for
M.FOLD_LIMIT = math.rad(70)         -- a joint bent more than this is not a carried pose's bend

type V3 = { number }
type Chain = { bones: { number }, first: number, factor: number, freq: number, s: V3, sv: V3 }
type Quat = { x: number, y: number, z: number, w: number }
type Sent = { q: Quat, at: number }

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
local fix: { [number]: Quat } = {} -- per bone: the model-space turn that unbends it
local since_send = 0
local cost_ms, cost_n = 0, 0
local bad = 0
local asks = 0
local miss = ""
local last_root: V3? = nil
local vel: V3 = { 0, 0, 0 }
local acc: V3 = { 0, 0, 0 }
local grip_t = 99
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

local IDENTITY: Quat = { x = 0, y = 0, z = 0, w = 1 }

local function qmul(a: Quat, b: Quat): Quat
    return {
        x = a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
        y = a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
        z = a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
        w = a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z,
    }
end

local function qconj(a: Quat): Quat
    return { x = -a.x, y = -a.y, z = -a.z, w = a.w }
end

-- The angle a turn turns by, radians.
function M.angle(q: Quat): number
    return 2 * math.atan2(math.sqrt(q.x * q.x + q.y * q.y + q.z * q.z), math.abs(q.w))
end

-- A turn given as axis times angle.
function M.turn(wx: number, wy: number, wz: number): Quat
    local ang = math.sqrt(wx * wx + wy * wy + wz * wz)
    if ang < 0.00001 then return IDENTITY end
    local sn = math.sin(ang / 2) / ang
    return { x = wx * sn, y = wy * sn, z = wz * sn, w = math.cos(ang / 2) }
end

-- The shortest turn that takes direction u onto direction v (unit vectors).
local function between(u: V3, v: V3): Quat
    local cx, cy, cz = u[2] * v[3] - u[3] * v[2], u[3] * v[1] - u[1] * v[3], u[1] * v[2] - u[2] * v[1]
    local sn = math.sqrt(cx * cx + cy * cy + cz * cz)
    local ang = math.atan2(sn, u[1] * v[1] + u[2] * v[2] + u[3] * v[3])
    if sn < 0.00001 then return IDENTITY end
    return M.turn(cx / sn * ang, cy / sn * ang, cz / sn * ang)
end

-- Unbends one chain of joints. `points` are the joints in order from the body's middle,
-- `dir` the unit direction the chain should run in. Returns, per joint, the model-space
-- turn to ADD at that joint's bone (each bone carries the bones after it, so a turn is what
-- is still missing after the turns before it), and the largest bend found, radians. Nil
-- when the points are not a chain (rubbish, or a joint bent past M.FOLD_LIMIT).
function M.unbend(points: { V3 }, dir: V3): ({ Quat }?, number)
    local turns: { Quat } = {}
    local before = IDENTITY
    local worst = 0
    for k = 1, #points do
        local own = IDENTITY
        if k < #points then
            local a, b = points[k], points[k + 1]
            local ux, uy, uz = b[1] - a[1], b[2] - a[2], b[3] - a[3]
            local ul = math.sqrt(ux * ux + uy * uy + uz * uz)
            if ul ~= ul then return nil, 0 end
            if ul > 0.002 then
                -- The whole turn this stretch needs, then what the bones before leave to do.
                local whole = between({ ux / ul, uy / ul, uz / ul }, dir)
                local ang = M.angle(whole)
                if ang ~= ang or ang > M.FOLD_LIMIT then return nil, ang end
                worst = math.max(worst, ang)
                own = qmul(qconj(before), whole)
                before = whole
            end
        end
        turns[k] = own
    end
    return turns, worst
end

-- A model-space turn as a turn in the axes of a bone whose model-space turn is q:
-- conj(q) w q, which is what the pose service multiplies on after the bone's own turn.
function M.in_bone_axes(w: Quat, q: Quat): Quat
    return qmul(qmul(qconj(q), w), q)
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
    rest, seen, bad, asks = nil, "", 0, 0
    fix = {}
    grip_t = 99
    sent = {}
    cost_ms, cost_n = 0, 0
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
            if d ~= d or d > MATCH ^ 2 then
                miss = string.format("bone %d read %.2f %.2f %.2f, game %.2f %.2f %.2f, posed %d", bone, q[1], q[2], q[3], mm[1], mm[2], mm[3], posed)
                good = false
                break
            end
        end
        if not good then break end
    end
    if not good then
        -- Often the address itself is stale (the skeleton asked for too early): ask the
        -- plugin again a few times before giving up on this fish.
        seen = ""
        bad += dt
        if bad > GIVE_UP then
            bad = 0
            asks += 1
            if asks > ASKS then
                stage = 3
                log("off for this fish: the skeleton read never matched it (" .. miss .. ")")
            else
                stage = 1
                local lo, hi = halves(e)
                vise.events.emit(EV_RESOLVE, lo .. " " .. hi)
            end
        end
        return false
    end
    rest, pos = block, read_pos
    fix = {}
    local tb, fb = chains[1].bones, chains[2].bones
    if #tb >= 2 and #fb >= 1 then
        -- The line of the body: from the root of the tail to the first bone of the front.
        local o, f = pos[tb[1]], pos[fb[1]]
        local dx, dy, dz = f[1] - o[1], f[2] - o[2], f[3] - o[3]
        local dl = math.sqrt(dx * dx + dy * dy + dz * dz)
        if dl > 0.005 then
            local fpts: { V3 }, tpts: { V3 } = {}, {}
            for _, bone in fb do table.insert(fpts, pos[bone]) end
            for _, bone in tb do table.insert(tpts, pos[bone]) end
            local fturns, fworst = M.unbend(fpts, { dx / dl, dy / dl, dz / dl })
            local tturns, tworst = M.unbend(tpts, { -dx / dl, -dy / dl, -dz / dl })
            if fturns and tturns then
                for k, bone in fb do fix[bone] = fturns[k] end
                for k, bone in tb do fix[bone] = tturns[k] end
                log(string.format("on: front bent up to %.0f deg, tail up to %.0f deg, straightened", math.deg(fworst), math.deg(tworst)))
            else
                log(string.format("on: a joint bent %.0f deg is not a carry's bend, left as it is", math.deg(math.max(fworst, tworst))))
            end
        end
    else
        log("on")
    end
    return true
end

-- Call every tick with the fish in the player's hand, or nil when there is none, when a
-- motion of the game's own is playing on it, or when its hold is meant to let it hang bent.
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

    -- Each chain's lag: a spring toward -gain * acceleration, in the fish's model space.
    -- want[bone] = the swing of that bone this tick, model space, axis times angle.
    local want: { [number]: V3 } = {}
    for _, c in chains do
        local n = #c.bones - c.first + 1
        if n < 1 or not SWING then continue end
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
            want[bone] = { (uy * s[3] - uz * s[2]) * share, (uz * s[1] - ux * s[3]) * share, (ux * s[2] - uy * s[1]) * share }
        end
    end

    -- One pose call at a time, and not every tick: the bone whose turn is furthest from what
    -- was last sent, or one whose turn is about to run out.
    since_send += 1
    if since_send < SEND_EVERY then return end
    local pick, pick_q, pick_score = -1, IDENTITY, 0
    for _, c in chains do
        for _, bone in c.bones do
            local w = want[bone]
            local q = fix[bone] or IDENTITY
            if w then q = qmul(M.turn(w[1], w[2], w[3]), q) end
            local was = sent[bone]
            local score
            if was == nil then
                -- never sent: only worth a call when there is a turn to make
                score = if M.angle(q) > SAME then 10 + M.angle(q) else 0
            elseif clock - was.at > RESEND then
                score = 5
            else
                local moved = M.angle(qmul(qconj(was.q), q))
                score = if moved > SAME then moved else 0
            end
            if score > pick_score then pick, pick_q, pick_score = bone, q, score end
        end
    end
    if pick < 0 then return end
    since_send = 0
    sent[pick] = { q = pick_q, at = clock }
    local o = pick * 0x30
    local own = M.in_bone_axes(pick_q, { x = buffer.readf32(block, o), y = buffer.readf32(block, o + 4), z = buffer.readf32(block, o + 8), w = buffer.readf32(block, o + 12) })
    local t0 = vise.time.clock()
    pcall(function() return vise.anim.pose.set(p, pick, { rot = own, additive = true, weight = 1, ttl = TTL * 1000 }) end)
    -- For the record, once per fish: what a pose call costs here.
    cost_ms += (vise.time.clock() - t0) * 1000
    cost_n += 1
    if cost_n == 20 then log(string.format("20 pose calls took %.1f ms each", cost_ms / 20)) end
end

return M
