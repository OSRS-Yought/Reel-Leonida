-- game/fish_sway: unbending a chain of joints, and a turn in a bone's own axes.
local Sway = require("reel_leonida/game/fish_sway")

local function near(a: number, b: number, what: string)
    check(math.abs(a - b) < 0.001, string.format("%s: %.4f, wanted %.4f", what, a, b))
end

local function qmul(a, b)
    return {
        x = a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
        y = a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
        z = a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
        w = a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z,
    }
end
local function rotate(q, v: { number }): { number }
    local r = qmul(qmul(q, { x = v[1], y = v[2], z = v[3], w = 0 }), { x = -q.x, y = -q.y, z = -q.z, w = q.w })
    return { r.x, r.y, r.z }
end

-- Where the joints end up when each bone gets its turn and carries the bones after it.
local function posed(points: { { number } }, turns): { { number } }
    local out = { points[1] }
    local whole = { x = 0, y = 0, z = 0, w = 1 }
    for k = 1, #points - 1 do
        whole = qmul(whole, turns[k])
        local a, b = points[k], points[k + 1]
        local d = rotate(whole, { b[1] - a[1], b[2] - a[2], b[3] - a[3] })
        local last = out[k]
        out[k + 1] = { last[1] + d[1], last[2] + d[2], last[3] + d[3] }
    end
    return out
end

-- The mackerel's tail as the carry left it (sweep 4): the first stretch kinked up, the rest
-- bent back down. A zigzag, which one turn at the root cannot undo.
local function seg(from: { number }, len: number, deg: number): { number }
    local a = math.rad(deg)
    return { from[1], from[2] - len * math.cos(a), from[3] + len * math.sin(a) }
end
local p1 = { 0, 0, 0 }
local p2 = seg(p1, 0.05, 19)
local p3 = seg(p2, 0.05, 3)
local p4 = seg(p3, 0.05, -2)
local p5 = seg(p4, 0.05, 0)
local tail = { p1, p2, p3, p4, p5 }
local turns, worst = Sway.unbend(tail, { 0, -1, 0 })
check(turns ~= nil, "a zigzag tail is unbent")
if turns then
    near(math.deg(worst), 19, "the largest bend is reported")
    near(math.deg(Sway.angle(turns[1])), 19, "the first bone undoes its own kink")
    near(math.deg(Sway.angle(turns[2])), 16, "the second gets only what the first left")
    near(Sway.angle(turns[5]), 0, "the last bone has no stretch of its own")
    local out = posed(tail, turns)
    for k = 2, 5 do
        near(out[k][1], 0, "joint " .. k .. " x")
        near(out[k][2], -0.05 * (k - 1), "joint " .. k .. " lies on the line")
        near(out[k][3], 0, "joint " .. k .. " z")
    end
end

-- A straight chain gets no turns.
turns, worst = Sway.unbend({ { 0, 0, 0 }, { 0, -0.05, 0 }, { 0, -0.1, 0 } }, { 0, -1, 0 })
check(turns ~= nil and Sway.angle((turns :: any)[1]) < 0.0001 and Sway.angle((turns :: any)[2]) < 0.0001, "a straight chain is left alone")
near(worst, 0, "and reports no bend")

-- A joint bent past the limit, or rubbish, is not a carry's bend: nothing is returned.
turns = Sway.unbend({ { 0, 0, 0 }, { 0, 0, 0.05 }, { 0, -0.05, 0.05 } }, { 0, -1, 0 })
check(turns == nil, "a 90 degree joint is refused")
local nan = 0 / 0
turns = Sway.unbend({ { 0, 0, 0 }, { nan, nan, nan } }, { 0, -1, 0 })
check(turns == nil, "NaN positions are refused")

-- Two joints on one spot are skipped, not divided by.
turns = Sway.unbend({ { 0, 0, 0 }, { 0, 0, 0 }, { 0, -0.05, 0 } }, { 0, -1, 0 })
check(turns ~= nil and Sway.angle((turns :: any)[1]) == 0, "joints on one spot get no turn")

-- A model-space turn about x, for a bone that is itself turned 90 degrees about z, is a
-- turn about the bone's own -y.
local h = math.sqrt(0.5)
local q = Sway.in_bone_axes(Sway.turn(0.2, 0, 0), { x = 0, y = 0, z = h, w = h })
near(q.x, 0, "bone axes x")
near(q.y, -math.sin(0.1), "bone axes y")
near(q.z, 0, "bone axes z")
near(q.w, math.cos(0.1), "bone axes w")
near(Sway.angle(Sway.turn(0, 0, 0)), 0, "no turn is the identity")
