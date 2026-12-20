-- reel_leonida.luau: Reel Leonida, a fishing overhaul for GTA VI story mode.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- 0.1 "Keep & Sell", first part: a kept fish goes into your hand, you store it in a cooler
-- you can set down, look into and carry, and saves. Selling comes with the buyers (game/buyers).
--
-- This file only wires the modules in scripts/lib/reel_leonida together.
-- Log lines start with [reel].

local Tuning = require("reel_leonida/data/tuning")
local Species = require("reel_leonida/data/species")
local Fishing = require("reel_leonida/game/fishing")
local World = require("reel_leonida/game/world")
local Ui = require("reel_leonida/game/ui")
local CoolerProp = require("reel_leonida/game/cooler_prop")
local FishHand = require("reel_leonida/game/fish_hand")
local CoolerStore = require("reel_leonida/game/cooler_store")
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
local keep_wait = false       -- KEEP is due once the fish has been held long enough
local day, hour = 0, 12
local in_mission = true
local ped: string? = nil
local rod_out = false
local poll_wait = 0.0
local running_for = 0.0
local plugin_told: string? = nil

local cooler_prompt: number? = nil
local tap_hold = TapHold.new(Tuning.HOLD_TO_CARRY)
local cooler_prompt_text = ""
local list_mode: string? = nil     -- "inside" while the list is open
local list_rows: { any } = {}
local list_page = 1

-- The fish out of the cooler: in the hand, on its way there, or put down near by. It is
-- not in the save; a reload puts it back into the cooler when there is room.
local hand_fish: any? = nil
local hand: any = { capacity = 1 }
function hand.count(_self: any): number return if hand_fish then 1 else 0 end
function hand.free(_self: any): number return 1 end
function hand.add(_self: any, f: any): (boolean, string?)
    if hand_fish then
        log("let go " .. Fish.weight_text(hand_fish) .. " (another fish was kept)")
    end
    hand_fish = f
    return true, nil
end
function hand.remove(_self: any, _index: number): any?
    local f = hand_fish
    hand_fish = nil
    return f
end

local function save()
    if not loaded then return end
    local ok, why = store:write({
        version = Save.VERSION,
        cooler = { capacity = cooler.capacity, fish = cooler:list() },
        market = market:state(),
    })
    if ok then log("saved mode=" .. store:mode()) else log("not saved: " .. tostring(why)) end
end

-- ---------------------------------------------------------------- the fish in the hand

local function store_fish(why: string): boolean
    local f = hand_fish
    if not f then return false end
    if not cooler:add(f) then return false end
    hand_fish = nil
    FishHand.remove()
    log(string.format("stored %s cooler=%d/%d (%s)", Fish.weight_text(f), cooler:count(), cooler.capacity, why))
    save()
    return true
end

-- Puts `hand_fish` into the player's hand. When the game will not do it, the fish goes
-- into the cooler instead, as before.
local function give_hand()
    local f, p = hand_fish, ped
    if not f then return end
    local s = Species.by_model[f.species]
    if p and s and FishHand.give(p, s.id) then return end
    log("the fish could not be put in the hand")
    if not store_fish("no hand") then
        hand_fish = nil
        log("and the cooler is full: fish let go")
    end
end

-- STORE FISH: the character walks to the cooler and puts the fish in (game/cooler_store).
-- The fish is booked when it has gone in. When the motion cannot start, it is booked at
-- once, as before.
local function store_by_hand()
    local p, box, e = ped, CoolerProp.entity(), FishHand.entity()
    if CoolerStore.busy() then return end
    if p and box and e and CoolerStore.begin(p, box, e) then
        log("storing: walking to the cooler")
        return
    end
    store_fish("stored by hand, no motion")
end

local function hand_tick(dt: number)
    local stored = CoolerStore.tick(dt)
    if stored == "stored" then
        FishHand.release()   -- the store has removed the fish itself
        if not store_fish("stored by hand") then hand_fish = nil end
    elseif stored == "failed" then
        log("storing: the fish or the cooler went away")
    end
    local event = FishHand.tick(dt, ped)
    if event == "in_hand" then
        log("fish in hand")
    elseif event == "let_go" then
        log("fish put down or thrown")
    elseif event == "lost" and hand_fish then
        log("the fish in the hand is gone from the world")
        if not store_fish("lost") then hand_fish = nil end
    end
    local p = ped
    if hand_fish and p and FishHand.state() == "ground" then
        local fx, fy = FishHand.pos()
        local px, py = World.player_pos(p)
        if fx and fy and px and py and (fx - px) ^ 2 + (fy - py) ^ 2 > Tuning.FISH_LEFT ^ 2 then
            log("let go " .. Fish.weight_text(hand_fish) .. " (left behind)")
            hand_fish = nil
            FishHand.remove()
        end
    end
end

-- ---------------------------------------------------------------- catch card

local function drop_keep_prompt()
    if keep_prompt then Ui.hud_prompt_hide(keep_prompt) end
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
    -- Nothing but the prompt is drawn: the game's own card names the fish and its weight,
    -- and Yought does not want extra lines of text on screen (2026-12-18).
    local _ = title
    log("card: " .. body)
    -- KEEP comes with the weight, about when the game's catch card opens. Made the moment
    -- the fish was in hand it showed before the card did (2026-12-18).
    keep_wait = false
    if prompt == nil then
        drop_keep_prompt()
    elseif flow.held_for < Tuning.KEEP_AFTER and not keep_prompt then
        keep_wait = true   -- the tick asks again
    elseif keep_prompt and keep_prompt_fish == flow.held and keep_prompt_text == prompt then
        return
    else
        drop_keep_prompt()
        keep_prompt = Ui.hud_prompt(prompt)
        keep_prompt_fish, keep_prompt_text = flow.held, prompt
        log(string.format("keep prompt id=%s text=%s", tostring(keep_prompt), prompt))
    end
end

local function make_flow(snapshot: any?)
    flow = Flow.new({
        cooler = hand,   -- a kept fish goes to the hand; the cooler is filled from there
        resolve = Weight.resolve,
        remove_fish = Fishing.remove_fish,
        on_change = function(v)
            view = v
            if v == nil then
                log("no fish in hand")
            elseif v.weight then
                log(string.format("weighed %s %s source=%s", v.species_name, Fish.oz_text(v.weight.weight_oz), v.weight.source))
            else
                log(string.format("held %s %s", v.species_name, tostring(flow and flow.model)))
            end
            show_view()
        end,
        on_kept = function(record)
            log("kept " .. Fish.weight_text(record) .. " " .. tostring(record.species))
            give_hand()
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
local carry_cooler: (p: string) -> ()

local function on_pick(row: number)
    local r = list_rows[row]
    log(string.format("list pick row=%d kind=%s", row, tostring(r and r.kind)))
    list_mode = nil   -- a pick closes the list; it is opened again below where it should stay
    if not r or r.enabled == false then return open_list("inside") end
    if r.kind == "more" then
        list_page += 1
        open_list("inside")
    elseif r.kind == "carry" then
        close_list()
        local p = ped
        if p then carry_cooler(p) end
    elseif r.kind == "fish" then
        -- taking a fish out: it goes to the hand, like a beer from one of the game's coolers
        if hand_fish or FishHand.state() ~= "none" then return open_list("inside") end
        local f = cooler:remove(r.index)
        if not f then return open_list("inside") end
        hand_fish = f
        log(string.format("took out %s cooler=%d/%d", Fish.weight_text(f), cooler:count(), cooler.capacity))
        save()
        close_list()
        give_hand()
    end
end

open_list = function(mode: string)
    Ui.list_close()
    list_rows = CoolerList.rows(cooler, market, day, list_page)
    if Ui.list_open(list_rows, on_pick, function()
        list_mode = nil
        log("list closed")
    end) then
        list_mode = mode
        log(string.format("list open rows=%d", #list_rows))
    else
        list_mode = nil
        log("list did not open")
    end
end

local function drop_cooler_prompt()
    if cooler_prompt then Ui.prompt_remove(cooler_prompt) end
    cooler_prompt = nil
    tap_hold:reset()
end

-- The game does the carry, and its own PUT DOWN and THROW prompts end it.
carry_cooler = function(p: string)
    close_list()
    if CoolerProp.pick_up(p) then
        drop_cooler_prompt()
        log("cooler picked up")
    else
        log("cooler could not be picked up")
    end
end

local function prompt_cooler()
    drop_cooler_prompt()
    local h = CoolerProp.entity()
    if h then
        cooler_prompt = Ui.prompt_on(h, "OPEN COOLER")
        cooler_prompt_text = "OPEN COOLER"
    end
end

-- TEMPORARY research switch (Num 1): carry the cooler with the carry the game's own
-- table gives this prop (0x2DF6A720) instead of the two-hand box carry, from the next
-- pick-up on. Remove before release.

local function cooler_tick(dt: number)
    local p = ped
    if select(2, pcall(vise.input.just_pressed, "NUMPAD1")) == true then
        local own = CoolerProp.style() ~= CoolerProp.STYLE_OWN
        CoolerProp.set_style(if own then CoolerProp.STYLE_OWN else CoolerProp.STYLE_BOX)
        log("research switch: cooler carry " .. (if own then "the game's own for this prop" else "two-hand box"))
        pcall(vise.subtitle.show, if own then "Cooler carry: the game's own fish-cooler carry" else "Cooler carry: two-hand box", 4000)
    end
    local event = CoolerProp.tick(dt, p)
    if event == "found" then
        prompt_cooler()
        log("cooler is down")
    elseif event == "put_down" then
        prompt_cooler()
        log("cooler put down")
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
        if far then
            close_list()
            drop_cooler_prompt()
            if not CoolerProp.place(p, 1.0, true) then log("the game did not take the cooler request") end
        end
    end

    -- With a fish in hand the cooler's prompt is taken away: in game the KEEP prompt did
    -- not draw on the catch card while the cooler's prompt was up near by (2026-12-18;
    -- whether that is the cause is being tested).
    local holding = flow ~= nil and flow.held ~= nil
    if holding and cooler_prompt then
        close_list()
        drop_cooler_prompt()
    elseif not holding and not cooler_prompt and state == "down" then
        prompt_cooler()
    end

    local id = cooler_prompt
    if not id or state ~= "down" then return end
    -- With a fish in the hand the cooler takes it: one press, no tap or hold.
    local storing = hand_fish ~= nil and FishHand.state() == "hand" and cooler:free() > 0 and not CoolerStore.busy()
    local text = if storing then "STORE FISH" else "OPEN COOLER"
    if text ~= cooler_prompt_text then
        Ui.prompt_text(id, text)
        cooler_prompt_text = text
        tap_hold:reset()
    end
    if storing then
        if Ui.prompt_pressed(id) then
            close_list()
            store_by_hand()
        end
        return
    end
    local what = tap_hold:step(dt, Ui.prompt_pressed(id), Ui.prompt_button_down())
    if what == "tap" then
        if not list_mode then
            list_page = 1
            open_list("inside")
        end
    elseif what == "hold" then
        carry_cooler(p)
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
    -- The kept fish in the hand is a carried ped too, and it is not a catch: KEEP on it
    -- (the button is also sprint) swapped the fish out from under the carry (2026-12-19).
    if fish and fish == FishHand.entity() then fish, model = nil, nil end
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

    if keep_wait and flow.held ~= nil and flow.held_for >= Tuning.KEEP_AFTER then show_view() end
    local v = view
    -- The prompt's own press is asked every tick (it is true for one update only); the
    -- button is also read directly, which is what worked in Round 1.
    local prompt_hit = keep_prompt ~= nil and Ui.hud_prompt_pressed(keep_prompt)
    if v and v.known and v.reason ~= "full" and loaded and (Ui.keep_pressed() or prompt_hit) then
        local ok, why = flow:keep()
        if not ok then log("keep refused: " .. tostring(why)) end
    end

    hand_tick(dt)
    cooler_tick(dt)
end)

vise.on_unload(function()
    Ui.close_all()
    -- the fish in the hand is not in the save: back into the cooler when there is room
    if hand_fish then pcall(store_fish, "reload") end
    CoolerStore.cancel()
    FishHand.remove()
    CoolerProp.remove()
end)

log("Reel Leonida " .. VERSION .. " loaded")
