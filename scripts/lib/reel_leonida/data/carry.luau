-- reel_leonida/data/carry: which of the game's animal carries a kept fish gets, and how
-- the fish is shifted and turned in it.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- The game has no carry for fish (its per-animal carry table holds 161 animals and no
-- fish), so the fish-carry plugin answers for them with a small animal's carry. Which one
-- looks right depends on the fish's size and build; these rules are what the review pass
-- in game came to (research/fish-carry-pick, 2026-12-19). Every individual fish is
-- measured, because the game scales each one: a species can sit on either side of a line.
--
-- Pure: no game calls. Lengths in metres, turns in degrees.

local M = {}

-- Carry configs (the game's hashes) and the animation set each one uses. The shift and
-- turn live in the animation set, six slots each.
M.FROG, M.IGUANA, M.RAT = 0x0962D042, 0xF0B34B1B, 0xFDF3060A
M.ARMADILLO, M.SOFTSHELL = 0xF816092B, 0xF5C4C2BD
M.TURTLE, M.CAIMAN = 0x5FC9153D, 0x4EB07709
M.ACTION = {
    [M.FROG] = 0x9EBE199A, [M.IGUANA] = 0x4BABDBCD, [M.RAT] = 0x7118F0A1,
    [M.ARMADILLO] = 0x500000F4, [M.SOFTSHELL] = 0xCEB30912,
    [M.TURTLE] = 0x471542B8, [M.CAIMAN] = 0x66EB7C7D,
    [0x1AFF408D] = 0xBB68EBC3, [0x25E20C4C] = 0x959B9287, [0x2ACBC2B7] = 0x959B9287, [0x42C055F4] = 0x959B9287, [0x44B16C54] = 0xBB74205B, [0x4815950F] = 0x6025B894, [0xC758F6C8] = 0xCE2CCCA9, [0xFBC1556C] = 0xC7B0CB9D,
} :: { [number]: number }
M.SLOTS = 6

-- The carrying flags a script-made iguana, seagull and pelican all have: with these a dead
-- fish is a carriable animal to the game (proven 2026-12-19).
M.FLAGS = { 1, 2, 3, 4, 8, 9, 10, 25, 32 }

M.TINY_UNDER = 0.30   -- below: the frog's hold
M.BIG_FROM = 0.80     -- from here: two arms in front (the snapping turtle's carry)

-- Species whose build, not their length, decides the hold, with the fish's shift and turn
-- in it (left-hand values). Keys are model IDs as VISE reports them.
--   Florida gar: slender and limp behind the shoulders. Two arms left one hand holding air;
--     the rat's hold, gripped behind the head with the body hanging, was accepted.
--   Northern red snapper: too deep for the iguana's fist. Belly in the palm on the softshell
--     turtle's hold, rolled and swung forward, was accepted.
local OWN: { [string]: { hold: number, pose: { number } } } = {
    ["0xB6E532E2CA5A44DB"] = { hold = M.RAT, pose = { -0.05, -0.14, -0.08, -15, 0, -19 } }, -- vise-validate: model-hash
    ["0x150551C453EA7AF1"] = { hold = M.SOFTSHELL, pose = { 0, 0, 0, -59, -54, 26 } }, -- vise-validate: model-hash
}
-- Holds given per species. These apply below BIG_FROM only; a bigger one of the species
-- goes on two arms like any big fish. The values go to every slot as they are (not mirrored).
local FITTED: { [string]: { hold: number, pose: { number } } } = {
    -- Only the thick fish, under the arm (in game, 2026-12-20).
    -- The one-hand bird holds fitted from the sweeps are gone: measured clean, they clamped
    -- the head and folded the body in real play (mackerel "a bad hold", snook "built like a
    -- seahorse"). Those fish hang from the iguana's hold, or the frog's when small, until one
    -- is seen to fail there in game.
    ["0x6BF3296CA050F086"] = { hold = 0xFBC1556C, pose = { 0, 0, 0, 0, 0, 0 } }, -- Black grouper, brown pelican under the arm; vise-validate: model-hash
    ["0xF9E6D0D00315F95F"] = { hold = 0xFBC1556C, pose = { 0, 0, 0, 0, 0, 0 } }, -- Hogfish, brown pelican under the arm; vise-validate: model-hash
    ["0x43593B465A4CAEE5"] = { hold = 0xFBC1556C, pose = { 0, 0, 0, 0, 0, 0 } }, -- Red lionfish, brown pelican under the arm; vise-validate: model-hash
    ["0xC141C11066A12B8F"] = { hold = 0xFBC1556C, pose = { 0, 0, 0, 0, 0, 0 } }, -- Atlantic spadefish, brown pelican under the arm; vise-validate: model-hash
    ["0x9C2151090FF80B2A"] = { hold = 0x1AFF408D, pose = { 0, 0, 0, 0, 0, 0 } }, -- Saltwater fish, great blue heron under the arm; vise-validate: model-hash
}
-- Eels: the iguana's hold folds them and both snake holds coil them. A short one hangs
-- from the armadillo's hold; a long one (green moray, 1.74 m) lies across the back of the
-- neck on the caiman's carry.
local EELS: { [string]: boolean } = {
    ["0xA6DA38950FE0CD06"] = true, -- American eel; vise-validate: model-hash
    ["0x3483B991545EB8C3"] = true, -- green moray eel; vise-validate: model-hash
    ["0xE07715A62483A78F"] = true, -- spotted moray eel; vise-validate: model-hash
}
local BIG_EEL = { -0.09, 0.0, -0.02, -20, 40, 0 }
-- Two arms in front, fitted on a 1.2 m cobia: back and up scale with length; sideways puts
-- the head-side hand at 80% of the way from the fish's origin to its nose (0.21 m is where
-- that hand is, less where the carry puts the origin unshifted).
local COBIA_LEN, COBIA_Y, COBIA_Z, COBIA_TILT = 1.2, 0.04, 0.13, 15
local HEAD_HAND, HAND_AT = 0.8, 0.21

-- Big fish measured on the two-arm carry one by one (in game, 2026-12-21): the cobia's
-- numbers put a deep or long fish through the chest or left a hand in the air. Rows are
-- { length the pose was fitted at, pose }, in order of length; a fish between two rows gets
-- the pose between them, one outside them the nearest row's. The stingray lies flat on both
-- palms at any size.
local FRONT: { [string]: { { any } } } = {
    ["0x5BA85D8A8C5DF8FF"] = { { 1.25, { 0.233, 0.382, 0.184, -80, 15, -52 } }, { 1.44, { 0.212, 0.462, 0.199, -79, 17, -53 } } }, -- Atlantic goliath grouper, upright; vise-validate: model-hash
    ["0x60484B4C8192A3B9"] = { { 1.39, { 0.214, -0.023, 0.434, 29, 54, 25 } }, { 1.51, { 0.242, 0.082, 0.438, 27, 54, 24 } } }, -- Atlantic bluefin tuna, on its side; vise-validate: model-hash
    ["0x04018E13211264C8"] = { { 1.71, { 0.365, 0.563, -0.137, -84, 14, -56 } } }, -- Atlantic sailfish; vise-validate: model-hash
    ["0xA81503572F836490"] = { { 1.59, { 0.168, 0.383, 0.122, -85, 13, -57 } }, { 1.68, { 0.170, 0.483, 0.094, -85, 11, -56 } } }, -- North Atlantic swordfish; vise-validate: model-hash
    ["0x3C01CDE11F3550CE"] = { { 1.63, { 0.494, 0.353, -0.017, -84, -2, -61 } }, { 1.71, { 0.596, 0.529, -0.094, -81, -8, -62 } } }, -- Blacktip shark, upright (sweep 6); vise-validate: model-hash
    ["0x4014084A72F4F532"] = { { 1.54, { 0.536, 0.434, -0.184, -84, -11, -60 } }, { 1.73, { 0.680, 0.551, -0.253, -86, -14, -61 } } }, -- Nurse shark; vise-validate: model-hash
}
local FRONT_ANY: { [string]: { { any } } } = {
    ["0x16D9C21E0562FBFB"] = { { 0.60, { 0.157, 0.006, 0.091, -36, 25, 4 } } }, -- Atlantic stingray, a flat tray; vise-validate: model-hash
}

local function front_pose(rows: { { any } }, length: number): { number }
    local low, high = rows[1], rows[#rows]
    for i = 1, #rows - 1 do
        if length >= rows[i][1] and length <= rows[i + 1][1] then low, high = rows[i], rows[i + 1] end
    end
    if length <= rows[1][1] then high = low elseif length >= rows[#rows][1] then low = high end
    local k = if high[1] > low[1] then (length - low[1]) / (high[1] - low[1]) else 0
    local pose = table.create(6)
    for j = 1, 6 do
        local v = low[2][j] + (high[2][j] - low[2][j]) * k
        pose[j] = if j <= 3 then math.round(v * 1000) / 1000 else math.round(v)
    end
    return pose
end

-- One-hand holds whose values are for the left hand: slot 0 is the right hand and gets
-- the mirror image. The rat's right hand sits 2 cm further out than a plain mirror.
local ONE_HAND: { [number]: boolean } = { [0x7118F0A1] = true, [0x4BABDBCD] = true }
local SLOT_ADD: { [number]: { [number]: { number } } } = {
    [0x7118F0A1] = { [0] = { -0.02, 0, 0, 0, 0, 0 } },
}

export type Pick = { config: number, action: number, pose: { number }, kind: string }

local function round2(v: number): number
    return math.round(v * 100) / 100
end

-- The carry for one fish. `model` is its model ID ("0x" + 16 hex digits), `length` the
-- distance between its two farthest bones, `nose` the distance from its origin to its nose.
function M.pick(model: string, length: number, nose: number): Pick
    local config, pose, kind = M.IGUANA, { 0, 0, 0, 0, 0, 0 }, "hand"
    local own = OWN[model]
    local big = length >= M.BIG_FROM and own == nil
    if own then
        config, pose, kind = own.hold, table.clone(own.pose), "own"
    elseif EELS[model] then
        if big then
            config, pose, kind = M.CAIMAN, table.clone(BIG_EEL), "neck"
        else
            config, kind = M.ARMADILLO, "hang"
        end
    elseif FRONT_ANY[model] or (big and FRONT[model]) then
        config, kind = M.TURTLE, "front"
        pose = front_pose(FRONT_ANY[model] or FRONT[model], length)
    elseif big then
        local k = length / COBIA_LEN
        config, kind = M.TURTLE, "front"
        pose = { round2(HAND_AT - HEAD_HAND * nose), round2(COBIA_Y * k), round2(COBIA_Z * k), 0, COBIA_TILT, 0 }
    elseif FITTED[model] then
        config, pose, kind = FITTED[model].hold, table.clone(FITTED[model].pose), "fitted"
    elseif length < M.TINY_UNDER then
        config, kind = M.FROG, "small"
    end
    return { config = config, action = M.ACTION[config], pose = pose, kind = kind }
end

-- The six "pose" messages for the fish-carry plugin: "0x<action set> <slot> x y z rx ry rz".
function M.pose_messages(action: number, pose: { number }): { string }
    local out: { string } = {}
    local add = SLOT_ADD[action]
    for slot = 0, M.SLOTS - 1 do
        local d = (if add then add[slot] else nil) or { 0, 0, 0, 0, 0, 0 }
        local m = if ONE_HAND[action] and slot == 0 then -1 else 1
        table.insert(out, string.format("0x%08X %d %.3f %.3f %.3f %.0f %.0f %.0f", action, slot,
            m * pose[1] + d[1], pose[2] + d[2], pose[3] + d[3], pose[4] + d[4], m * pose[5] + d[5], m * pose[6] + d[6]))
    end
    return out
end

-- A carrying flag as the 64-bit mask text the native takes.
function M.flag_mask(i: number): string
    local digits = table.create(16, "0")
    digits[16 - i // 4] = string.format("%X", 2 ^ (i % 4))
    return "0x" .. table.concat(digits)
end

-- Length and nose distance from bone positions (any one frame of reference). The first
-- point is the fish's origin; the nose is the end of the fish nearer to it.
function M.measure(points: { { number } }): (number, number)
    local function far(p: { number }, q: { number }): number
        return math.sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2 + (p[3] - q[3]) ^ 2)
    end
    if #points == 0 then return 0, 0 end
    local len, a, b = 0, points[1], points[1]
    for i = 1, #points do
        for k = i + 1, #points do
            local d = far(points[i], points[k])
            if d > len then len, a, b = d, points[i], points[k] end
        end
    end
    return len, math.min(far(points[1], a), far(points[1], b))
end

return M
