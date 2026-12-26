-- reel_leonida/data/tuning: every number that gets balanced in play.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- All of these are first guesses. Change them here, nowhere else.

return {
    COOLER_CAPACITY = 12,        -- fish the 0.1 cooler holds
    WEIGHT_WAIT = 1.0,           -- seconds to wait for fish-tap's reading before an estimate
    POLL_EVERY = 0.1,            -- seconds between catch polls
    SIZE_BONUS = 0.5,            -- extra price per lb at the top of a species' range
    DEFAULT_PRICE_PER_LB = 8,    -- species with no price yet
    LEVEL_MULT = { 0.6, 0.8, 1.0, 1.25 }, -- price at a buyer's LOW, MEDIUM, HIGH, HIGHEST demand
    SALES_PER_LEVEL = 8,         -- fish of one water sold to a buyer before their level drops one
    SALES_RECOVER_PER_DAY = 8,   -- of those sales forgotten per in-game day (one level a day)
    SALES_MAX = 24,              -- most sales remembered (three levels down)
    BUYER_NEAR = 60,             -- metres at which a spawned buyer appears
    BUYER_FAR = 120,             -- ... and is removed
    FOCUS_GRACE = 6.0,           -- seconds the SELL FISH row stays after the player looks away
    HOLD_TO_CARRY = 0.7,         -- seconds the cooler's button is held before it is picked up
    COOLER_SHOWN = 80,           -- metres from where the cooler was left at which it is put into the world
    COOLER_HIDDEN = 120,         -- metres at which it is taken out again (it stays where it was left)
    KEEP_AFTER = 3.0,            -- seconds a fish is held before KEEP shows (the catch card opens about then)
    FISH_LEFT = 30,              -- metres from a fish put down or thrown at which it counts as let go
    GOOD_RATE = 0.7,             -- what a Good fish fetches of a Fresh one's price
    SPOILED_RATE = 0.1,          -- a Spoiled fish, at a bait shop (chum); no one else takes it
    MAX_DAY_JUMP = 30,           -- most days the market advances in one step
}
