-- game/fish_sway: the straightening turn and its change into a bone's own axes.
local Sway = require("reel_leonida/game/fish_sway")

local function near(a: number, b: number, what: string)
    check(math.abs(a - b) < 0.001, string.format("%s: %.4f, wanted %.4f", what, a, b))
end

-- Turns v by the turn w (axis times angle).
local function turned(v: { number }, w: { number }): { number }
    local ang = math.sqrt(w[1] ^ 2 + w[2] ^ 2 + w[3] ^ 2)
    if ang == 0 then return v end
    local k = { w[1] / ang, w[2] / ang, w[3] / ang }
    local c, s = math.cos(ang), math.sin(ang)
    local d = k[1] * v[1] + k[2] * v[2] + k[3] * v[3]
    local x = { k[2] * v[3] - k[3] * v[2], k[3] * v[1] - k[1] * v[3], k[1] * v[2] - k[2] * v[1] }
    return { v[1] * c + x[1] * s + k[1] * d * (1 - c), v[2] * c + x[2] * s + k[2] * d * (1 - c), v[3] * c + x[3] * s + k[3] * d * (1 - c) }
end

-- A fish along y: head at +y, root at 0, tail folded 30 degrees up from straight back.
local a = math.rad(30)
local head, root = { 0, 0.3, 0 }, { 0, 0, 0 }
local tail = { 0, -0.2 * math.cos(a), 0.2 * math.sin(a) }
local fix, bent = Sway.straighten(head, root, tail)
near(math.deg(bent), 30, "the fold is measured")
local t = turned(tail, fix)
near(t[1], 0, "straightened tail x")
near(t[2], -0.2, "straightened tail lies straight behind the head")
near(t[3], 0, "straightened tail z")

-- A straight fish, and a fold under 3 degrees, are left alone.
fix, bent = Sway.straighten(head, root, { 0, -0.2, 0 })
check(fix[1] == 0 and fix[2] == 0 and fix[3] == 0, "a straight fish gets no turn")
fix = Sway.straighten(head, root, { 0, -0.2 * math.cos(math.rad(2)), 0.2 * math.sin(math.rad(2)) })
check(fix[1] == 0 and fix[2] == 0 and fix[3] == 0, "a 2 degree fold gets no turn")

-- A 65 degree fold is straightened by 60 at most; 90 is not a fold and gets nothing.
local b = math.rad(65)
fix, bent = Sway.straighten(head, root, { 0, -0.2 * math.cos(b), 0.2 * math.sin(b) })
near(math.deg(math.sqrt(fix[1] ^ 2 + fix[2] ^ 2 + fix[3] ^ 2)), 60, "the turn is capped")
fix, bent = Sway.straighten(head, root, { 0, 0, 0.2 })
check(fix[1] == 0 and fix[2] == 0 and fix[3] == 0, "a 90 degree bend is not undone")
near(math.deg(bent), 90, "but it is reported")

-- Rubbish in (a skeleton read that is not this fish) gives no turn.
local nan = 0 / 0
fix = Sway.straighten({ nan, nan, nan }, root, tail)
check(fix[1] == 0 and fix[2] == 0 and fix[3] == 0, "NaN positions give no turn")
fix = Sway.straighten(root, root, tail)
check(fix[1] == 0 and fix[2] == 0 and fix[3] == 0, "head on the root gives no turn")

-- A model-space turn about x, for a bone that is itself turned 90 degrees about z, is a
-- turn about the bone's own -y (v' = conj(q) v q).
local h = math.sqrt(0.5)
local q = Sway.in_bone_axes(0.2, 0, 0, 0, 0, h, h)
near(q.x, 0, "bone axes x")
near(q.y, -math.sin(0.1), "bone axes y")
near(q.z, 0, "bone axes z")
near(q.w, math.cos(0.1), "bone axes w")
q = Sway.in_bone_axes(0, 0, 0, 0, 0, h, h)
check(q.w == 1 and q.x == 0, "no turn is the identity")
