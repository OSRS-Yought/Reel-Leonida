-- reel_leonida/inventory/freshness: how a kept fish goes from Fresh to Good to Spoiled.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- A fish carries one number, `spoil`: 0 when landed, 1 where it turns Good, 2 where it is
-- Spoiled. It moves with the game's clock, at a speed set by where the fish is: loose (in
-- the hand, on the ground), in a vehicle's storage, or on ice in the cooler.
--
-- No game calls in this file.

local M = {}

export type Place = "loose" | "trunk" | "cooler"

-- Game hours from landed to Good, and from landed to Spoiled, in each place.
M.HOURS = {
    loose = { good = 1, spoiled = 3 },
    trunk = { good = 3, spoiled = 8 },
    cooler = { good = 8, spoiled = 24 },
}
M.NAMES = { "Fresh", "Good", "Spoiled" }
M.MOST_HOURS = 24 * 30   -- a step longer than this is a clock that jumped, not time that passed

local function spoil_of(fish: any): number
    local s = fish.spoil
    return if type(s) == "number" and s == s and s > 0 then math.min(s, 2) else 0
end

-- 1 Fresh, 2 Good, 3 Spoiled.
function M.grade(fish: any): number
    local s = spoil_of(fish)
    return if s >= 2 then 3 elseif s >= 1 then 2 else 1
end

function M.name(fish: any): string
    return M.NAMES[M.grade(fish)]
end

-- Moves `fish` on by `hours` game hours in `place`. Returns true when its grade changed.
function M.pass(fish: any, place: Place, hours: number): boolean
    local rate = M.HOURS[place]
    if not rate or type(hours) ~= "number" or hours ~= hours or hours <= 0 then return false end
    hours = math.min(hours, M.MOST_HOURS)
    local before = M.grade(fish)
    local s = spoil_of(fish)
    if s < 1 then
        local need = (1 - s) * rate.good
        if hours < need then
            s += hours / rate.good
            hours = 0
        else
            s, hours = 1, hours - need
        end
    end
    if hours > 0 and s < 2 then
        s = math.min(2, s + hours / (rate.spoiled - rate.good))
    end
    fish.spoil = s
    return M.grade(fish) ~= before
end

-- Game hours between two readings of the clock ({ day, hour, minute?, month?, dom? } from
-- game/world: `day` is an index that grows with the date, `dom` the day of the month).
-- 0 when the clock went back or there is no earlier reading. Over a month's end the earlier
-- reading counts as that month's last day.
function M.hours_passed(was: any, now: any): number
    if type(was) ~= "table" or type(now) ~= "table" then return 0 end
    local a = was.hour + (was.minute or 0) / 60
    local b = now.hour + (now.minute or 0) / 60
    if now.day == was.day then return math.max(0, b - a) end
    if now.day < was.day then return 0 end
    local days = now.day - was.day
    if was.month ~= now.month or days > 30 then days = math.max(1, now.dom or 1) end
    return (days - 1) * 24 + (24 - a) + b
end

return M
