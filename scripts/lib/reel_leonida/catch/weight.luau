-- reel_leonida/catch/weight: the weight of a caught fish.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- First choice: the game's own number, from the fish-tap plugin (source = "game").
-- Fallback: a roll inside the species' range (source = "estimated"). The roll follows the
-- formula published by Leonida Fishing Club's research (see NOTICE.md): uniform inside a
-- slice of the range, 75-100% in that species' hotspot, 50-90% at dawn or dusk
-- (05:00-09:00 and 17:00-21:00), 0-50% otherwise. An estimate can differ from the game's
-- catch card, so every record says which source it came from.
--
-- No game calls in this file. The caller passes the hour and hotspot state in.

local FishTap = require("reel_leonida/catch/fish_tap")
local Species = require("reel_leonida/data/species")

local M = {}

export type Weight = {
    weight_oz: number,    -- whole ounces; fish records store this
    weight_lb: number,    -- unrounded pounds
    source: string,       -- "game" or "estimated"
    size_class: string?,  -- size-class hash text, only from the game
}

export type Context = { hour: number?, in_hotspot: boolean?, random: (() -> number)? }

-- The catch card drops the fraction of an ounce (confirmed 2026-12-18: 14.676 lb shows as
-- 14 lb 10 oz, 13.976 lb as 13 lb 15 oz). The small nudge keeps an exact ounce from
-- landing one short because of float error.
local function to_oz(lb: number): number
    return math.max(1, math.floor(lb * 16 + 1e-4))
end

function M.band(ctx: Context?): (number, number)
    if ctx and ctx.in_hotspot then return 0.75, 1.00 end
    local hour = ctx and ctx.hour
    if hour and ((hour >= 5 and hour < 9) or (hour >= 17 and hour < 21)) then return 0.50, 0.90 end
    return 0.00, 0.50
end

-- A rolled weight for this species, or nil for a species we do not know or have no range for.
function M.roll(model_id: string, ctx: Context?): Weight?
    local species = Species.by_id[model_id]
    if not species then return nil end
    local min_lb, max_lb = species.min_lb, species.max_lb
    if not min_lb or not max_lb then return nil end
    local low, high = M.band(ctx)
    local r = ((ctx and ctx.random) or math.random)()
    local lb = min_lb + (max_lb - min_lb) * (low + (high - low) * r)
    return { weight_oz = to_oz(lb), weight_lb = lb, source = "estimated" }
end

-- The weight to record for this fish.
function M.resolve(handle: string, model_id: string?, ctx: Context?): Weight?
    local seen = FishTap.take(handle)
    if seen and seen.weight_lb then
        return {
            weight_oz = to_oz(seen.weight_lb),
            weight_lb = seen.weight_lb,
            source = "game",
            size_class = seen.size_class,
        }
    end
    return if model_id then M.roll(model_id, ctx) else nil
end

M.to_oz = to_oz

return M
