-- Tap or hold on one prompt.
local TapHold = require("reel_leonida/ui/tap_hold")

local function run(steps, hold)
    local th = TapHold.new(hold or 0.7)
    local out = {}
    for _, s in steps do table.insert(out, th:step(s[1], s[2], s[3]) or "-") end
    return table.concat(out, " ")
end

-- step(dt, pressed, down): pressed = the prompt reported a press this tick, down = button still held
check(run({ { 0.1, true, true }, { 0.1, false, true }, { 0.1, false, false } }) == "- - tap", "a short press is a tap, on release")
check(run({ { 0.1, true, true }, { 0.3, false, true }, { 0.3, false, true }, { 0.3, false, true } }) == "- - - hold",
    "held past the time is a hold")
check(run({ { 0.1, true, true }, { 0.4, false, true }, { 0.4, false, true }, { 0.4, false, true }, { 0.1, false, false } })
    == "- - hold - -", "a hold reports once and its release is not a tap")
check(run({ { 0.1, true, false } }) == "tap", "a press with the button already up (keyboard) is a tap at once")
check(run({ { 0.1, false, true }, { 0.9, false, true }, { 0.1, false, false } }) == "- - -", "no prompt press, nothing")
check(run({ { 0.1, true, true }, { 0.1, false, false }, { 0.1, true, true }, { 0.1, false, false } }) == "- tap - tap", "two taps")
local th = TapHold.new(0.7)
th:step(0.1, true, true)
th:step(0.35, false, true)
check(math.abs(th:progress() - 0.5) < 1e-9, "progress is the part of the hold done")
th:reset()
check(th:progress() == 0 and th:step(0.1, false, false) == nil, "reset forgets a press in flight")
