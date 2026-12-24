-- cooler_spot.luau: where a cooler the mod sets down by itself may stand.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- A cooler made a metre to the player's right went wherever that point was: over the edge
-- of a pier, half on a kerb, inside a wall. This picks the first of a few places around the
-- player that is flat, on the player's own level, in reach without a wall between, and has
-- ground under the whole footprint of the box. It asks the world through two functions it is
-- given, so it holds no game calls of its own:
--   ground(x, y) -> height, upness   the ground under a point (nil when there is none);
--                                    upness is the z of the surface normal, 1 on level ground
--   clear(x, y, z) -> boolean        true when nothing stands between the player and the point
local M = {}

M.HALF = 0.30          -- half the box's longest side, m: the footprint is tested as a square
M.UNEVEN = 0.06        -- the five heights under the box may differ by this much, m
M.LEVEL = 0.5          -- the place may lie this far above or below the player's feet, m
M.UPNESS = 0.94        -- the ground may lean some 20 degrees

-- right, left, ahead; then closer in; behind last (the player does not see it there)
local PLACES = {
    { 1.0, 0.0 }, { -1.0, 0.0 }, { 0.0, 1.0 },
    { 0.7, 0.0 }, { -0.7, 0.0 }, { 0.0, 0.7 },
    { 0.0, -1.0 },
}
local NAMES = { "right", "left", "ahead", "right, close", "left, close", "ahead, close", "behind" }

local function number(v: any): boolean
    return type(v) == "number" and v == v and math.abs(v) ~= math.huge
end

-- What is wrong with a box centred on x, y; nil when it may stand there, with its height.
local function fault(ground: (number, number) -> (number?, number?), x: number, y: number, feet: number): (string?, number?)
    local z, up = ground(x, y)
    if not number(z) or not number(up) then return "no ground", nil end
    local zc = z :: number
    if (up :: number) < M.UPNESS then return "too steep", nil end
    if math.abs(zc - feet) > M.LEVEL then return "another level", nil end
    local lo, hi = zc, zc
    for _, c in { { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } } do
        local cz = ground(x + c[1] * M.HALF, y + c[2] * M.HALF)
        if not number(cz) then return "an edge", nil end
        lo, hi = math.min(lo, cz :: number), math.max(hi, cz :: number)
    end
    if hi - lo > M.UNEVEN then return "uneven", nil end
    return nil, hi
end

-- The place for a cooler beside a player at px, py with feet at height `feet`, facing fx, fy.
-- Returns { x, y, z, name }, or nil and why every place was turned down.
function M.pick(ground: (number, number) -> (number?, number?), clear: (number, number, number) -> boolean,
    px: number, py: number, feet: number, fx: number, fy: number): ({ x: number, y: number, z: number, name: string }?, string?)
    local len = math.sqrt(fx * fx + fy * fy)
    if not number(len) or len < 1e-6 then fx, fy, len = 0, 1, 1 end
    fx, fy = fx / len, fy / len
    local rx, ry = fy, -fx   -- the player's right
    local said = {}
    for i, p in PLACES do
        local x, y = px + rx * p[1] + fx * p[2], py + ry * p[1] + fy * p[2]
        local why, z = fault(ground, x, y, feet)
        if not why and not clear(x, y, (z :: number) + 0.3) then why = "something in the way" end
        if not why then return { x = x, y = y, z = z :: number, name = NAMES[i] }, nil end
        table.insert(said, NAMES[i] .. ": " .. (why :: string))
    end
    return nil, table.concat(said, "; ")
end

return M
