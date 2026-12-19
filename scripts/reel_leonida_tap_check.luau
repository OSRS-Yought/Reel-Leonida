-- reel_leonida_tap_check.luau: test logger for the fish-tap plugin. READ-ONLY.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- Changes nothing in the game. Writes lines starting with [reel-tap] to vise.log:
-- the plugin's state, every catch the plugin reports, and the weight the mod would record
-- for each fish you hold. Works with or without the plugin installed.
-- Temporary: delete this file once the real mod's catch module lands.

local Game = require("reel_leonida/game/fishing")
local FishTap = require("reel_leonida/catch/fish_tap")
local Weight = require("reel_leonida/catch/weight")
local Species = require("reel_leonida/data/species")

local function log(s: string) vise.log("[reel-tap] " .. s) end

local function lb_oz(oz: number): string
    return string.format("%d lb %d oz", oz // 16, oz % 16)
end

FishTap.start()
FishTap.listen(function(kind, data)
    if kind == "status" then
        log(string.format("plugin %s: %s (%s)", tostring(data.version), tostring(data.state), tostring(data.reason)))
    elseif kind == "catch" then
        local raw = data.raw
        log(string.format("CAUGHT weight_lb=%s (%s) size_class=%s shape_ok=%s handle=%s args=%s",
            tostring(data.weight_lb), if data.weight_lb then lb_oz(Weight.to_oz(data.weight_lb)) else "?",
            data.size_class, tostring(data.shape_ok), if data.handle then "ok" else "BAD",
            table.concat(raw.args or {}, " ")))
    elseif kind == "weighed" then
        log(string.format("WEIGHED u32_0=%s i32_1=%s f32_2=%s argc=%s args=%s", tostring(data.u32_0),
            tostring(data.i32_1), tostring(data.f32_2), tostring(data.arg_count), table.concat(data.args or {}, " ")))
    end
end)

local POLL_EVERY = 0.25 -- seconds between game checks
local RESOLVE_AFTER = 1.0 -- give the plugin's event a moment to arrive before falling back
local wait = 0.0
local rod_out = false
local held: string? = nil
local held_model: string? = nil
local held_for = 0.0
local resolved = false
local announced_absent = false
local uptime = 0.0

vise.on_tick(function(dt: number)
    uptime += dt
    -- Weights are wanted while a rod is out or a known fish is in hand. Carrying something
    -- else does not switch the plugin on.
    FishTap.update(dt, rod_out or (held_model ~= nil and Species.by_id[held_model] ~= nil))

    if not announced_absent and uptime > 15 and not FishTap.present() then
        announced_absent = true
        log("no fish-tap plugin answered; weights will be estimates")
    end

    wait -= dt
    if wait > 0 then return end
    wait = POLL_EVERY

    local ped = Game.player_ped()
    if not ped then return end
    local now_out = Game.rod_out(ped)
    if now_out ~= rod_out then
        rod_out = now_out
        log("rod " .. (if rod_out then "out" else "away") .. "; plugin state " .. FishTap.state())
    end

    local fish, model = Game.carried_ped(ped)
    if fish ~= held then
        held, held_model, held_for, resolved = fish, model, 0.0, false
        if fish then
            local species = model and Species.by_id[model]
            log("carrying " .. (if species then species.name else "unknown model") .. " model=" .. tostring(model))
        end
    elseif fish and not resolved then
        held_for += POLL_EVERY
        if held_for >= RESOLVE_AFTER then
            resolved = true
            local w = Weight.resolve(fish, held_model, { hour = Game.clock_hour(), in_hotspot = false })
            if w then
                log(string.format("RECORD %s source=%s (%.4f lb) hour=%s", lb_oz(w.weight_oz), w.source,
                    w.weight_lb, tostring(Game.clock_hour())))
            else
                log("RECORD none: not a caught fish (no catch from the plugin, model not a known species)")
            end
        end
    end
end)
