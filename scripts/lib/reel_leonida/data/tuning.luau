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
    FLOOD_STEP = 0.02,           -- multiplier a water category loses per fish sold
    RECOVER_PER_DAY = 0.15,      -- multiplier regained per in-game day
    MULT_MIN = 0.5,              -- clamp on a category's multiplier (design 7.4)
    MULT_MAX = 2.0,
    WANTED_COUNT = 2,            -- wanted species per day
    WANTED_BONUS = 1.5,          -- what a wanted species pays on top
    TOP_BONUS = 1.25,            -- extra a day's top buyer pays for their category
    DEMAND_HIGH = 0.9,           -- category multiplier at or above which demand reads HIGH
    DEMAND_MEDIUM = 0.7,         -- ... and MEDIUM; below is LOW
    BUYER_NEAR = 60,             -- metres at which a spawned buyer appears
    BUYER_FAR = 120,             -- ... and is removed
    FOCUS_GRACE = 6.0,           -- seconds the SELL FISH row stays after the player looks away
    HOLD_TO_CARRY = 0.7,         -- seconds the cooler's button is held before it is picked up
    COOLER_FAR = 40,             -- metres from a set-down cooler at which it comes to you again
    KEEP_AFTER = 1.5,            -- seconds a fish is held before KEEP shows (the catch card opens about then)
    FISH_LEFT = 30,              -- metres from a fish put down or thrown at which it counts as let go
    MAX_DAY_JUMP = 30,           -- most days the market advances in one step
}
