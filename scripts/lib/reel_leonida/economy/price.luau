-- reel_leonida/economy/price: what one fish is worth.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- price = price per lb x weight x (1 + SIZE_BONUS x where the weight sits in the species'
-- range) x the buyer's rate x the market multiplier, in whole dollars, at least 1.
-- Prices are our own numbers. No game calls in this file.

local Tuning = require("reel_leonida/data/tuning")

local M = {}

-- `s` is the fish's row in data/species, or nil for a species the roster does not know.
function M.quote(f: any, s: any?, buyer_mod: number, mult: number): number
    local lb = f.oz / 16
    local per_lb = (s and s.price_per_lb) or Tuning.DEFAULT_PRICE_PER_LB
    local q = 0
    local low, high = s and s.min_lb, s and s.max_lb
    if low and high and high > low then
        q = math.clamp((lb - low) / (high - low), 0, 1)
    end
    local price = per_lb * lb * (1 + Tuning.SIZE_BONUS * q) * buyer_mod * mult
    return math.max(1, math.floor(price + 0.5))
end

return M
