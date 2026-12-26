-- reel_leonida/ui/tap_hold: one prompt, two actions. Tap does one thing, hold another.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- The game reports a prompt's press when the button goes down. From there this watches
-- the button: let go early and it was a tap, keep it down and it becomes a hold.
-- No game calls in this file.
--
-- The game's own tap-and-hold prompts (LOOT / PICK UP on a body) draw a ring that fills.
-- How scripts ask for that ring is not known yet (research/carry-loot), so this is timed.

local TapHold = {}
TapHold.__index = TapHold

function TapHold.new(hold_seconds: number)
    return setmetatable({ hold = hold_seconds, held = nil :: number? }, TapHold)
end

-- Call every tick. `pressed`: the prompt reported a press this tick. `down`: the button
-- is down right now. Returns "tap", "hold" or nil.
function TapHold:step(dt: number, pressed: boolean, down: boolean): string?
    local held = self.held
    if held == nil then
        if not pressed then return nil end
        if not down then return "tap" end   -- a key, or already released
        self.held = 0.0
        return nil
    end
    if not down then
        self.held = nil
        return "tap"
    end
    held += dt
    if held >= self.hold then
        self.held = nil
        return "hold"
    end
    self.held = held
    return nil
end

-- 0 to 1: how far a hold in flight has come.
function TapHold:progress(): number
    local held = self.held
    return if held == nil then 0 else math.clamp(held / self.hold, 0, 1)
end

function TapHold:reset()
    self.held = nil
end

return TapHold
