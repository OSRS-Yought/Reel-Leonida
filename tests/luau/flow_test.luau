-- The catch flow: held -> weighed -> kept or released. No game here: fake resolve/remove.
local Flow = require("reel_leonida/catch/flow")
local Cooler = require("reel_leonida/inventory/cooler")
local Tuning = require("reel_leonida/data/tuning")

local PERMIT = "0x8D8BB9C60CC63D76"
local A, B = string.rep("\1", 16), string.rep("\2", 16)
local GAME = { weight_oz = 257, weight_lb = 16.0625, source = "game", size_class = "0xDEADBEEF" }

local function rig(capacity, opts)
    opts = opts or {}
    local r = { views = {}, kept = {}, removed = {}, resolves = 0, tap = opts.tap, estimate = opts.estimate,
        remove_ok = true }
    r.cooler = Cooler.new(capacity or 12)
    r.deps = {
        cooler = r.cooler,
        -- like Weight.resolve: the game's weight if the plugin saw this fish, else an
        -- estimate, which needs a model
        resolve = function(_handle, model, _ctx)
            r.resolves += 1
            if r.tap then return r.tap end
            if model ~= nil then return r.estimate end
            return nil
        end,
        remove_fish = function(h) table.insert(r.removed, h); return r.remove_ok end,
        on_change = function(view) table.insert(r.views, view or false) end,
        on_kept = function(f) table.insert(r.kept, f) end,
    }
    r.flow = Flow.new(r.deps, opts.snapshot)
    return r
end
local function snap(fish, model, extra)
    local s = { fish = fish, model = model, lure = "0xBCB496219FFA23DF", x = 1.5, y = 2.5, z = 3.5,
        day = 4012, hour = 7, unix = 1797000000, in_mission = false }
    for k, v in extra or {} do s[k] = v end
    return s
end
local function last(r) return r.views[#r.views] end

-- the plugin already reported this fish: weighed at once
local r = rig(12, { tap = GAME })
r.flow:poll(0.1, snap(A, PERMIT))
check(last(r) and last(r).can_keep and last(r).weight.weight_oz == 257 and last(r).species_name == "Permit",
    "a fish the plugin reported is weighed on the first poll")
check(last(r).known == true and last(r).reason == nil, "and is known with no reason against keeping")

-- no plugin reading yet: not weighed until WEIGHT_WAIT, then the estimate
r = rig(12, { estimate = { weight_oz = 80, weight_lb = 5.0, source = "estimated" } })
r.flow:poll(0.1, snap(A, PERMIT))
check(last(r) and last(r).can_keep == false and last(r).reason == "not_weighed" and last(r).weight == nil,
    "no reading yet means not weighed")
local ok, why = r.flow:keep()
check(ok == false and why == "not_weighed", "keep is refused until weighed")
for _ = 1, math.ceil(Tuning.WEIGHT_WAIT / 0.1) + 1 do r.flow:poll(0.1, snap(A, PERMIT)) end
check(last(r).can_keep and last(r).weight.source == "estimated", "after the wait the estimate is used")
local before = #r.views
r.flow:poll(0.1, snap(A, PERMIT))
check(#r.views == before, "on_change is only called when the view changes")

-- a late plugin reading replaces nothing once weighed, and a reading inside the wait is taken
r = rig(12, {})
r.flow:poll(0.1, snap(A, PERMIT))
r.tap = GAME
r.flow:poll(0.1, snap(A, PERMIT))
check(last(r).can_keep and last(r).weight.source == "game", "a reading that arrives inside the wait is taken")

-- unknown model
r = rig(12, { tap = GAME })
r.flow:poll(0.1, snap(A, "0x0000000000000001"))
check(last(r).known == false and last(r).can_keep == false and last(r).reason == "unknown_species",
    "an unknown model cannot be kept")
ok, why = r.flow:keep()
check(ok == false and why == "unknown_species", "keep says why")
r.flow:poll(0.1, snap(nil, nil))
r.flow:poll(0.1, snap(B, "0x0000000000000001"))
check(TEST.log_count("[reel] unknown fish model 0x0000000000000001") == 1, "an unknown model is logged once a session")

-- known species, no range and no game weight
r = rig(12, {})
for _ = 1, 15 do r.flow:poll(0.1, snap(A, PERMIT)) end
check(last(r).known and last(r).can_keep == false and last(r).reason == "not_weighed",
    "a known species with no weight at all cannot be kept")

-- keep: one record, fish removed, later presses and polls add nothing
r = rig(12, { tap = GAME })
check(select(2, r.flow:keep()) == "nothing_held", "nothing held, nothing kept")
r.flow:poll(0.1, snap(A, PERMIT))
ok, why = r.flow:keep()
check(ok == true and why == nil and r.cooler:count() == 1 and #r.kept == 1 and r.removed[1] == A, "keep makes one record and removes the fish")
local f = r.cooler:list()[1]
check(f.species == "crf_permit_generic_m_00" and f.oz == 257 and f.source == "game" and f.size_class == "0xDEADBEEF"
    and f.lure == "0xBCB496219FFA23DF" and f.x == 1.5 and f.day == 4012 and f.hour == 7 and f.unix == 1797000000,
    "the record carries species, weight, lure, place and time")
check(last(r) == false, "the view is cleared after a keep")
ok, why = r.flow:keep()
check(ok == false and why == "nothing_held" and r.cooler:count() == 1, "a second press adds nothing")
r.flow:poll(0.1, snap(A, PERMIT))
r.flow:poll(0.1, snap(A, PERMIT))
check(r.cooler:count() == 1 and last(r) == false and select(2, r.flow:keep()) == "nothing_held",
    "a late poll of the same fish is ignored")
r.flow:poll(0.1, snap(nil, nil))
r.flow:poll(0.1, snap(B, PERMIT))
check(last(r) and last(r).can_keep, "the next fish starts a new hold")

-- remove failed: the record is taken back
r = rig(12, { tap = GAME })
r.remove_ok = false
r.flow:poll(0.1, snap(A, PERMIT))
ok, why = r.flow:keep()
check(ok == false and why == "remove_failed" and r.cooler:count() == 0 and #r.kept == 0, "a fish that cannot be removed is not recorded")

-- full cooler
r = rig(1, { tap = GAME })
r.flow:poll(0.1, snap(A, PERMIT)); r.flow:keep()
r.flow:poll(0.1, snap(nil, nil))
r.flow:poll(0.1, snap(B, PERMIT))
check(last(r).can_keep == false and last(r).reason == "full", "the view says the cooler is full")
ok, why = r.flow:keep()
check(ok == false and why == "full" and r.cooler:count() == 1 and #r.removed == 1, "a full cooler refuses and the fish stays in hand")

-- missions
r = rig(12, { tap = GAME })
r.flow:poll(0.1, snap(A, PERMIT))
r.flow:poll(0.1, snap(A, PERMIT, { in_mission = true }))
check(last(r) == false, "a mission clears the view")
ok, why = r.flow:keep()
check(ok == false and why == "mission" and r.cooler:count() == 0, "and refuses a keep")
r.flow:poll(0.1, snap(A, PERMIT))
check(last(r) and last(r).can_keep, "the view comes back when the mission ends")

-- release: the fish goes without a keep
r = rig(12, { tap = GAME })
r.flow:poll(0.1, snap(A, PERMIT))
r.flow:poll(0.1, snap(nil, nil))
check(last(r) == false and r.cooler:count() == 0, "letting go clears the view and keeps nothing")

-- hot reload mid-hold
r = rig(12, { tap = GAME })
r.flow:poll(0.1, snap(A, PERMIT))
local saved = r.flow:snapshot()
local r2 = rig(12, { snapshot = saved })      -- the new script: the plugin record is used up
r2.flow:poll(0.1, snap(A, PERMIT))
check(last(r2) and last(r2).can_keep and last(r2).weight.weight_oz == 257 and r2.resolves == 0,
    "a snapshot keeps the hold and its weight")
check(r2.flow:keep() == true and r2.flow:keep() == false and r2.cooler:count() == 1, "one keep after a reload yields one record")
local r3 = rig(12, { snapshot = r2.flow:snapshot(), tap = GAME })
r3.flow:poll(0.1, snap(A, PERMIT))
check(r3.cooler:count() == 0 and last(r3) == nil and select(2, r3.flow:keep()) == "nothing_held",
    "a reload after a keep still ignores that fish")
check(Flow.new(r.deps, "garbage") ~= nil and Flow.new(r.deps, { held = 5 }) ~= nil, "a bad snapshot is ignored")
