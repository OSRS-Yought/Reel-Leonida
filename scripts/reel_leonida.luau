-- reel_leonida.luau: Reel Leonida, a fishing overhaul for GTA VI story mode.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- 0.1 "Keep & Sell", first part: keep a caught fish, a cooler you can set down, look
-- into and carry, and saves. Selling comes with the buyers (game/buyers).
--
-- This file only wires the modules in scripts/lib/reel_leonida together.
-- Log lines start with [reel].

local Tuning = require("reel_leonida/data/tuning")
local Species = require("reel_leonida/data/species")
local Fishing = require("reel_leonida/game/fishing")
local World = require("reel_leonida/game/world")
local Ui = require("reel_leonida/game/ui")
local CoolerProp = require("reel_leonida/game/cooler_prop")
local FishTap = require("reel_leonida/catch/fish_tap")
local Weight = require("reel_leonida/catch/weight")
local Flow = require("reel_leonida/catch/flow")
local Fish = require("reel_leonida/inventory/fish")
local Cooler = require("reel_leonida/inventory/cooler")
local Market = require("reel_leonida/economy/market")
local Price = require("reel_leonida/economy/price")
local Save = require("reel_leonida/persist/save")
local Store = require("reel_leonida/persist/store")
local CatchCard = require("reel_leonida/ui/catch_card")
local CoolerList = require("reel_leonida/ui/cooler_list")
local TapHold = require("reel_leonida/ui/tap_hold")

local VERSION = "0.1.0-dev"
local PLUGIN_WAIT = 20.0    -- seconds to wait for fish-tap before saying it is missing
local CARRY_GRACE = 1.0     -- seconds after a pick-up before SET DOWN counts

local function log(s: string) vise.log("[reel] " .. s) end

local pool: { string } = {}
for _, s in Species.list do table.insert(pool, s.model) end

-- ---------------------------------------------------------------- state

local store = Store.new()
local cooler = Cooler.new(Tuning.COOLER_CAPACITY)
local market = Market.new(nil, pool)
local flow: any = nil
local loaded = false          -- a save (or "no save yet") has been read
local view: any = nil         -- what the catch card shows; nil for nothing
local keep_prompt: number? = nil
local keep_prompt_fish: string? = nil
local keep_prompt_text: string? = nil
local day, hour = 0, 12
local in_mission = true
local ped: string? = nil
local rod_out = false
local poll_wait = 0.0
local running_for = 0.0
local plugin_told: string? = nil

local cooler_prompt: number? = nil
local tap_hold = TapHold.new(Tuning.HOLD_TO_CARRY)
local carried_for = 0.0
local list_mode: string? = nil     -- "inside", "release" or "confirm" while the list is open
local list_rows: { any } = {}
local list_page = 1
local confirm_index = 0

local function save()
    if not loaded then return end
    local ok, why = store:write({
        version = Save.VERSION,
        cooler = { capacity = cooler.capacity, fish = cooler:list() },
        market = market:state(),
    })
    if ok then log("saved mode=" .. store:mode()) else log("not saved: " .. tostring(why)) end
end

-- ---------------------------------------------------------------- catch card

local function drop_keep_prompt()
    if keep_prompt then Ui.prompt_remove(keep_prompt) end
    keep_prompt, keep_prompt_fish, keep_prompt_text = nil, nil, nil
end

local function show_view()
    local v = view
    if v == nil or flow == nil or flow.held == nil then
        drop_keep_prompt()
        return
    end
    local est: number? = nil
    local s = flow.model and Species.by_id[flow.model]
    if s and v.weight then
        est = Price.quote({ oz = v.weight.weight_oz }, s, 1.0, market:multiplier(s.model, s.water, day))
    end
    local title, body, prompt = CatchCard.text(v, cooler, est)
    Ui.card(title, body, 6)
    if prompt == nil then
        drop_keep_prompt()
    elseif keep_prompt and keep_prompt_fish == flow.held then
        if keep_prompt_text ~= prompt then
            Ui.prompt_text(keep_prompt, prompt)
            keep_prompt_text = prompt
        end
    else
        drop_keep_prompt()
        keep_prompt = Ui.prompt_on(flow.held, prompt)
        keep_prompt_fish, keep_prompt_text = flow.held, prompt
    end
end

local function make_flow(snapshot: any?)
    flow = Flow.new({
        cooler = cooler,
        resolve = Weight.resolve,
        remove_fish = Fishing.remove_fish,
        on_change = function(v)
            view = v
            if v == nil then
                log("released")
            elseif v.weight then
                log(string.format("weighed %s %s source=%s", v.species_name, Fish.oz_text(v.weight.weight_oz), v.weight.source))
            else
                log(string.format("held %s %s", v.species_name, tostring(flow and flow.model)))
            end
            show_view()
        end,
        on_kept = function(record)
            local title, body = CatchCard.kept(record, cooler)
            Ui.card(title, body, 5)
            log(string.format("kept %s cooler=%d/%d", body, cooler:count(), cooler.capacity))
            save()
        end,
    }, snapshot)
end
make_flow(nil)

local function take_state(state: any)
    cooler = Cooler.new(state.cooler.capacity, state.cooler.fish)
    market = Market.new(state.market, pool)
    loaded = true
    make_flow(if flow then flow:snapshot() else nil)
    log(string.format("loaded mode=%s cooler=%d/%d%s", store:mode(), cooler:count(), cooler.capacity,
        if store:reason() then " (" .. tostring(store:reason()) .. ")" else ""))
    if store:mode() == "off" then
        Ui.card("REEL LEONIDA", "This save's fish data can't be read, so nothing will be saved this session.", 10)
    end
end

-- ---------------------------------------------------------------- the cooler in the world

local function close_list()
    if list_mode then Ui.list_close() end
    list_mode = nil
end

local open_list: (mode: string) -> ()

local function on_pick(row: number)
    local r = list_rows[row]
    if not r or r.enabled == false then return end
    if r.kind == "more" then
        list_page += 1
        open_list(list_mode or "inside")
    elseif r.kind == "release" then
        list_page = 1
        open_list("release")
    elseif r.kind == "carry" then
        close_list()
        local p = ped
        if p and CoolerProp.pick_up(p) then
            carried_for = 0.0
            if cooler_prompt then Ui.prompt_text(cooler_prompt, "SET DOWN") end
            log("cooler picked up (list)")
        end
    elseif r.kind == "fish" and list_mode == "release" then
        confirm_index = r.index
        open_list("confirm")
    elseif r.kind == "yes" then
        local gone = cooler:remove(confirm_index)
        if gone then
            log(string.format("let go %s cooler=%d/%d", Fish.weight_text(gone), cooler:count(), cooler.capacity))
            save()
        end
        list_page = 1
        open_list("inside")
    elseif r.kind == "no" then
        open_list("release")
    end
end

open_list = function(mode: string)
    Ui.list_close()
    if mode == "release" and cooler:count() == 0 then mode = "inside" end
    if mode == "inside" then
        list_rows = CoolerList.rows(cooler, market, day, list_page)
    elseif mode == "release" then
        list_rows = CoolerList.release_rows(cooler, list_page)
    else
        local f = cooler:list()[confirm_index]
        if not f then return open_list("inside") end
        list_rows = CoolerList.confirm_rows(f)
    end
    if Ui.list_open(list_rows, on_pick, function() list_mode = nil end) then
        list_mode = mode
    else
        list_mode = nil
    end
end

local function drop_cooler_prompt()
    if cooler_prompt then Ui.prompt_remove(cooler_prompt) end
    cooler_prompt = nil
    tap_hold:reset()
end

local function set_cooler_down(p: string, side: boolean)
    close_list()
    drop_cooler_prompt()
    if not CoolerProp.place(p, 1.0, side) then log("the game did not take the cooler request") end
end

local function cooler_tick(dt: number)
    local p = ped
    local event = CoolerProp.tick(dt)
    if event == "found" then
        local h = CoolerProp.entity()
        if h then cooler_prompt = Ui.prompt_on(h, "OPEN COOLER") end
        log("cooler is down")
    elseif event == "lost" then
        drop_cooler_prompt()
        close_list()
        log("cooler is gone from the world")
    end
    if not p or in_mission or not loaded then return end

    local state = CoolerProp.state()
    -- The cooler comes along: when the rod is out and it is not near, it is set beside you.
    if rod_out and state ~= "coming" and state ~= "carried" then
        local far = state == "none"
        if state == "down" then
            local cx, cy = CoolerProp.pos()
            local px, py = World.player_pos(p)
            if cx and cy and px and py then
                far = (cx - px) ^ 2 + (cy - py) ^ 2 > Tuning.COOLER_FAR ^ 2
            end
        end
        if far then set_cooler_down(p, true) end
    end

    local id = cooler_prompt
    if not id then return end
    if state == "carried" then
        carried_for += dt
        if Ui.prompt_pressed(id) and carried_for >= CARRY_GRACE then
            log("cooler set down")
            set_cooler_down(p, false)
        end
        return
    end
    local what = tap_hold:step(dt, Ui.prompt_pressed(id), Ui.prompt_button_down())
    if what == "tap" then
        if not list_mode then
            list_page = 1
            Ui.card(CoolerList.title(cooler), "Hold the button on the cooler to carry it.", 4)
            open_list("inside")
        end
    elseif what == "hold" then
        close_list()
        if CoolerProp.pick_up(p) then
            carried_for = 0.0
            Ui.prompt_text(id, "SET DOWN")
            log("cooler picked up")
        end
    end
end

-- ---------------------------------------------------------------- fish-tap is required

local function plugin_tick()
    local state, reason = FishTap.state()
    local told: string? = nil
    if state == "absent" then
        if running_for >= PLUGIN_WAIT then told = "absent" end
    elseif state == "busy" and rod_out then
        told = "busy"
    end
    if told == plugin_told then return end
    plugin_told = told
    if told == "absent" then
        log("fish-tap plugin not found: the mod stays off")
        Ui.card("REEL LEONIDA", "The fish-tap plugin is missing, so Reel Leonida is off. Put fish-tap.asi in the plugins folder.", 12)
    elseif told == "busy" then
        log("fish-tap cannot read weights: " .. reason)
        Ui.card("REEL LEONIDA", "Another mod is using the game's call tracer, so fish weights will be estimates.", 10)
    end
end

-- ---------------------------------------------------------------- tick

local function poll(dt: number)
    ped = Fishing.player_ped()
    local p = ped
    if not p then return end
    in_mission = World.in_mission()
    local clock = World.clock()
    if clock then
        day, hour = clock.day, clock.hour
        market:advance(day)
    end
    rod_out = Fishing.rod_out(p)
    local fish, model = Fishing.carried_ped(p)
    local x, y, z = World.player_pos(p)
    flow:poll(dt, {
        fish = fish, model = model, lure = if fish then Fishing.lure_model(p) else nil,
        x = x or 0, y = y or 0, z = z or 0,
        day = day, hour = hour, unix = vise.time.now(),
        in_mission = in_mission,
    })
end

FishTap.start()

vise.on_tick(function(dt: number)
    running_for += dt
    Ui.tick()
    local state = store:poll()
    if state then take_state(state) end

    FishTap.update(dt, rod_out or (flow ~= nil and flow.held ~= nil))
    plugin_tick()
    if plugin_told == "absent" then return end

    poll_wait -= dt
    if poll_wait <= 0 then
        local step = Tuning.POLL_EVERY - poll_wait
        poll_wait = Tuning.POLL_EVERY
        poll(step)
    end

    local v = view
    if v and v.can_keep and loaded and Ui.keep_pressed() then
        local ok, why = flow:keep()
        if not ok then log("keep refused: " .. tostring(why)) end
    end

    cooler_tick(dt)
end)

vise.on_unload(function()
    Ui.close_all()
    CoolerProp.remove()
end)

log("Reel Leonida " .. VERSION .. " loaded")
