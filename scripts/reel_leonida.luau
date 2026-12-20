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
local CoolerTake = require("reel_leonida/game/cooler_take")
local FishTap = require("reel_leonida/catch/fish_tap")
local Weight = require("reel_leonida/catch/weight")
local Flow = require("reel_leonida/catch/flow")
local Fish = require("reel_leonida/inventory/fish")
local Cooler = require("reel_leonida/inventory/cooler")
local Market = require("reel_leonida/economy/market")
local Price = require("reel_leonida/economy/price")
local Sell = require("reel_leonida/economy/sell")
local SellPoints = require("reel_leonida/data/sell_points")
local Buyers = require("reel_leonida/game/buyers")
local SellScreen = require("reel_leonida/ui/sell_screen")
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
local tally: { [string]: { caught: number, sold: number } } = {}   -- the player's record per species
local counted_fish: string? = nil   -- the held fish already counted as caught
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
local cooler_locked = false   -- the cooler's pick-up is off while a fish is in the hand
local tap_hold = TapHold.new(Tuning.HOLD_TO_CARRY)
local cooler_prompt_text = ""
local list_mode: string? = nil     -- "inside" while the list is open
local list_rows: { any } = {}
local list_page = 1

-- The fish out of the cooler: in a hand, on their way there, or put down near by. Each is
-- { rec = the fish record, h = its game/fish_hand object }. They are not in the save; a
-- reload puts them back into the cooler while there is room.
local out: { any } = {}
local storing_entry: any? = nil    -- the one the character is putting into the cooler
local taking_entry: any? = nil     -- the one the character is reaching into the cooler for
local give_hand: (entry: any, from_cooler: boolean?) -> ()

local hand: any = { capacity = 1 }
function hand.count(_self: any): number return #out end
function hand.free(_self: any): number return 1 end
function hand.add(_self: any, f: any): (boolean, string?)
    local entry = { rec = f, h = FishHand.new() }
    table.insert(out, entry)
    return true, nil
end
function hand.remove(_self: any, _index: number): any?
    local entry = table.remove(out)
    if not entry then return nil end
    entry.h:remove()
    return entry.rec
end

local function save()
    if not loaded then return end
    local ok, why = store:write({
        version = Save.VERSION,
        cooler = { capacity = cooler.capacity, fish = cooler:list() },
        market = market:state(),
        tally = tally,
    })
    if ok then log("saved mode=" .. store:mode()) else log("not saved: " .. tostring(why)) end
end

-- ---------------------------------------------------------------- the fish in the hand

local function forget(entry: any)
    local i = table.find(out, entry)
    if i then table.remove(out, i) end
    if storing_entry == entry then storing_entry = nil end
    if taking_entry == entry then taking_entry = nil end
end

-- Whether any fish is still on its way to a hand.
local function fish_coming(): boolean
    for _, e in out do
        if e.h:state() == "coming" then return true end
    end
    return false
end

-- The fish the cooler would take: the one the game names as carried.
local function fish_to_store(): any?
    local p = ped
    local first = p and FishHand.carried(p)
    if not first then return nil end
    for _, e in out do
        if e.h:entity() == first and e.h:state() == "hand" then return e end
    end
    return nil
end

local function store_fish(entry: any, why: string): boolean
    if not cooler:add(entry.rec) then return false end
    forget(entry)
    entry.h:remove()
    log(string.format("stored %s cooler=%d/%d (%s)", Fish.weight_text(entry.rec), cooler:count(), cooler.capacity, why))
    save()
    return true
end

-- Puts the entry's fish into the player's hand. When the game will not do it, the fish
-- goes into the cooler instead, as before.
give_hand = function(entry: any, from_cooler: boolean?)
    local p = ped
    local s = Species.by_model[entry.rec.species]
    -- Out of the cooler: the character walks up and reaches in (game/cooler_take), and
    -- the fish, made unseen at the cooler, goes to the hand when the hand is in there.
    local box = CoolerProp.entity()
    if from_cooler and p and s and box and not CoolerStore.busy() and CoolerTake.begin(p, box) then
        local bx, by, bz = CoolerProp.pos()
        if bx and by and bz and entry.h:give(p, s.id, rod_out, { bx, by, bz + 0.3 }) then
            taking_entry = entry
            log("taking out: walking to the cooler")
            return
        end
        CoolerTake.cancel()
    end
    if p and s and entry.h:give(p, s.id, rod_out) then return end
    log("the fish could not be put in the hand")
    if not store_fish(entry, "no hand") then
        forget(entry)
        log("and the cooler is full: fish let go")
    end
end

-- STORE FISH: the character walks to the cooler and puts the fish in (game/cooler_store).
-- The fish is booked when it has gone in. When the motion cannot start, it is booked at
-- once, as before.
local function store_by_hand()
    local entry = fish_to_store()
    if CoolerStore.busy() or not entry then return end
    local p, box, e = ped, CoolerProp.entity(), entry.h:entity()
    if p and box and e and CoolerStore.begin(p, box, e) then
        storing_entry = entry
        log("storing: walking to the cooler")
        return
    end
    store_fish(entry, "stored by hand, no motion")
end

local function hand_tick(dt: number)
    local stored = CoolerStore.tick(dt)
    local se = storing_entry
    if stored == "stored" and se then
        se.h:release()   -- the store has removed the fish itself
        if not store_fish(se, "stored by hand") then forget(se) end
    elseif stored == "failed" then
        storing_entry = nil
        log("storing: could not get to the cooler, or the fish or the cooler went away")
    elseif stored == "done" then
        storing_entry = nil
    end
    local took = CoolerTake.tick(dt)
    local te = taking_entry
    if took == "reach" and te then
        te.h:go()
        log("taking out: hand in the cooler")
    elseif took == "failed" or took == "done" then
        if te then te.h:go() end   -- never leave a fish waiting
        taking_entry = nil
    end
    FishHand.tick_all(dt)
    local p = ped
    local px, py = nil, nil
    if p then px, py = World.player_pos(p) end
    for i = #out, 1, -1 do
        local e = out[i]
        local event = e.h:tick(dt, p)
        if event == "in_hand" then
            log("fish in hand")
        elseif event == "let_go" then
            log("fish put down or thrown")
        elseif event == "lost" then
            log("a fish out of the cooler is gone from the world")
            if not store_fish(e, "lost") then forget(e) end
        end
        if out[i] == e and e.h:state() == "ground" then
            local fx, fy = e.h:pos()
            if fx and fy and px and py and (fx - px) ^ 2 + (fy - py) ^ 2 > Tuning.FISH_LEFT ^ 2 then
                log("let go " .. Fish.weight_text(e.rec) .. " (left behind)")
                forget(e)
                e.h:remove()
            end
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
                -- the record: every fish landed and weighed counts once, kept or not
                local held = flow and flow.held
                local row = flow and flow.model and Species.by_id[flow.model]
                if held and row and held ~= counted_fish then
                    counted_fish = held
                    local t = tally[row.model] or { caught = 0, sold = 0 }
                    t.caught += 1
                    tally[row.model] = t
                end
                log(string.format("weighed %s %s source=%s", v.species_name, Fish.oz_text(v.weight.weight_oz), v.weight.source))
            else
                log(string.format("held %s %s", v.species_name, tostring(flow and flow.model)))
            end
            show_view()
        end,
        on_kept = function(record)
            log("kept " .. Fish.weight_text(record) .. " " .. tostring(record.species))
            local entry = out[#out]
            if entry and entry.rec == record then give_hand(entry) end
        end,
    }, snapshot)
end
make_flow(nil)

local function take_state(state: any)
    cooler = Cooler.new(state.cooler.capacity, state.cooler.fish)
    market = Market.new(state.market, pool)
    tally = state.tally or {}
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
        -- one at a time on the way out; fish already out (in a hand, on the ground) stay
        if fish_coming() or CoolerTake.busy() or CoolerStore.busy() then return open_list("inside") end
        local f = cooler:remove(r.index)
        if not f then return open_list("inside") end
        local entry = { rec = f, h = FishHand.new() }
        table.insert(out, entry)
        log(string.format("took out %s cooler=%d/%d", Fish.weight_text(f), cooler:count(), cooler.capacity))
        save()
        close_list()
        give_hand(entry, true)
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

-- TEMPORARY research key (Num 1): mark the cooler carriable, which brings up the game's
-- own unlabelled pick-up, and put the next label on it. 0 = no label; the others are the
-- label hashes the game was seen setting on people (carry-loot recording); what they read
-- is not known. Remove before release.
-- Seen in game 2026-12-19 (Yought): these pick the prompt's button and ring, not its text.
-- 0xDE9414A9 = left trigger with a ring (the focus on a person); 0x267A1B80 and 0x06EC1D85
-- = no interaction at all; 0xD76C500E = an interaction with no button shown.
-- Round five (2026-12-20). Seen in game: a prompt with the modifier 0x9AE074FF
-- (PLAYER::_ADD_INTERACTION_OPTION_FLAG, a key of the game's playeractionmodifiers table)
-- is drawn with a ring that fills on hold; two standalone prompts on the cooler never show
-- together. A body's PICK UP + LOOT are two ENTITY interactions, so this registers the
-- cooler's two prompts that way. Struct layout from the research thread's reading of the
-- native: A = target (+0x00 entity, +0x24 kind, 2 = an entity), B = settings (all zero =
-- the game's defaults, as the game itself passes for bodies).
local HOLD = 0x9AE074FF
local entity_prompts: { number } = {}

-- `writes`: u32s written into the settings block, as offset, value, offset, value...
-- `at`: an offset from the entity, in metres (target kind 3), so two prompts sit at two spots
-- the way the trunk's do.
local function entity_prompt(h: string, text: string, hold: boolean, writes: { number }?, at: { number }?): number?
    local a, b = buffer.create(0x40), buffer.create(0x100)
    buffer.writestring(a, 0, h)
    buffer.writeu32(a, 0x24, if at then 3 else 2)
    if at then
        buffer.writef32(a, 0x10, at[1])
        buffer.writef32(a, 0x14, at[2])
        buffer.writef32(a, 0x18, at[3])
    end
    if writes then
        for i = 1, #writes, 2 do buffer.writeu32(b, writes[i], writes[i + 1]) end
    end
    local ok, id = pcall(vise.native.call, "PLAYER::_REGISTER_ENTITY_INTERACTION", "buf,buf->i32", a, b)
    if not ok or type(id) ~= "number" or id == 0 then
        log("research: entity prompt not made: " .. tostring(id))
        return nil
    end
    table.insert(entity_prompts, id)
    local tb = buffer.create(#text + 1)
    buffer.writestring(tb, 0, text)
    pcall(vise.native.call, "VISE::_SET_INTERACTION_PROMPT_TEXT", "i32,buf->", id, tb)
    if hold then pcall(vise.native.call, "PLAYER::_ADD_INTERACTION_OPTION_FLAG", "i32,u32->", id, HOLD) end
    pcall(vise.native.call, "PLAYER::_INCLUDE_INTERACTION", "i32->", id)
    pcall(vise.native.call, "PLAYER::_GRANT_INTERACTION", "i32->", id)
    return id
end

local function entity_prompts_drop()
    for _, id in entity_prompts do
        pcall(vise.native.call, "PLAYER::_UNREGISTER_STANDALONE_INTERACTION", "i32->", id)
    end
    table.clear(entity_prompts)
end

-- Round nine. The button is the input slot of the PLAYER ACTION a prompt resolves to
-- (research thread, from playeractions): 0xD8565365 names the action "Radio", hence D-pad
-- left. The trunk's entries (Pick Up 0x42A63EC7, Storage 0xA4E4CCC4) gave two POINTS on the
-- cooler, the second hard to aim at, so these set the two apart the way the trunk does.
local PICK, STORE = { 0x04, 0x42A63EC7, 0x60, 0x35BF351F }, { 0x04, 0xA4E4CCC4, 0x60, 0xD84800EA }
-- In game: PICK + STORE below gave two stacked lines, on Y and on X, but both read OPEN
-- COOLER. These look for the right words on each.
-- In game: no ENTITY prompt on the Y slot ever drew beside the Storage one; the Y line
-- that did stack with it was the mod's own plain prompt. So: plain prompt on Y, trunk
-- Storage on X.
local RESEARCH_WAYS: { any } = {
    { hold = false },
    { hold = true },    -- the same with the hold ring on Y
}
local research_way = 0
local research_pick: number? = nil
local research_open: number? = nil
local research_was: { [number]: boolean } = {}

local function research_pressed(id: number?): boolean
    if not id then return false end
    local ok, done = pcall(vise.native.call, "PLAYER::_GET_HAS_INTERACTION_BEEN_COMPLETED", "i32->b", id)
    local now = ok and done == true
    local before = research_was[id] == true
    research_was[id] = if now then true else nil
    return now and not before
end

local function cooler_tick(dt: number)
    local p = ped
    if research_pressed(research_pick) then
        log("research: entity PICK UP completed")
        entity_prompts_drop()
        research_pick, research_open = nil, nil
        if p then carry_cooler(p) end
    elseif research_pressed(research_open) then
        log("research: entity OPEN COOLER completed")
        open_list("inside")
    end
    if select(2, pcall(vise.input.just_pressed, "NUMPAD1")) == true and p and CoolerProp.state() == "none" then
        -- research: no rod needed, the first press sets the mod's cooler down
        log("research: cooler asked for, " .. tostring(CoolerProp.place(p, 1.0, true)))
    elseif select(2, pcall(vise.input.just_pressed, "NUMPAD1")) == true then
        entity_prompts_drop()
        research_pick, research_open = nil, nil
        local h = CoolerProp.entity()
        if h and CoolerProp.state() == "down" then
            drop_cooler_prompt()
            -- With both blocks alike the game gave ONE interaction for the two calls (same
            -- id twice, in game 2026-12-20), so PICK UP gets a key of its own: the body
            -- pick-up's prompt key or its action key, in the three places it may belong.
            research_way = research_way % #RESEARCH_WAYS + 1
            local w = RESEARCH_WAYS[research_way]
            research_pick = Ui.prompt_on(h, "PICK UP")
            if research_pick then
                table.insert(entity_prompts, research_pick)
                if w.hold then
                    pcall(vise.native.call, "PLAYER::_ADD_INTERACTION_OPTION_FLAG", "i32,u32->", research_pick, HOLD)
                end
            end
            research_open = entity_prompt(h, string.format("STORAGE (%d/%d)", cooler:count(), cooler.capacity), false, STORE)
        end
        log(string.format("research: entity prompts way %d, pick %s open %s", research_way, tostring(research_pick), tostring(research_open)))
        pcall(vise.subtitle.show, string.format("Cooler entity prompts %d of %d", research_way, #RESEARCH_WAYS), 4000)
    end
    local event = CoolerProp.tick(dt, p)
    if event == "found" then
        prompt_cooler()
        log("cooler is down")
    elseif event == "picked_up" then
        close_list()
        drop_cooler_prompt()
        log("cooler picked up with the game's own prompt")
    elseif event == "put_down" then
        prompt_cooler()
        log("cooler put down")
    elseif event == "lost" then
        drop_cooler_prompt()
        close_list()
        log("cooler is gone from the world")
    end
    if not p or in_mission or not loaded then return end

    -- With a fish in the hand the cooler is not for picking up: Y there stores the fish.
    local fish_held = fish_to_store() ~= nil
    if fish_held ~= cooler_locked then
        cooler_locked = fish_held
        CoolerProp.set_pickable(not fish_held)
        log("cooler pick-up " .. (if fish_held then "off (fish in hand)" else "on"))
    end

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
    elseif not holding and not cooler_prompt and state == "down" and not research_pick and not research_open then
        -- (not while the research prompts are up: this one came straight back beside them
        -- and was the "second OPEN COOLER" on Y in the 2026-12-20 tests)
        prompt_cooler()
    end

    local id = cooler_prompt
    if not id or state ~= "down" then return end
    -- With a fish in the hand the cooler takes it: one press, no tap or hold.
    local storing = fish_to_store() ~= nil and cooler:free() > 0 and not CoolerStore.busy() and not CoolerTake.busy()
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

-- ---------------------------------------------------------------- selling

local buyers = Buyers.new(SellPoints.list, {
    focus = Ui.focus_target, model = World.model, pos = World.player_pos,
    row_add = Ui.row_add, row_pressed = Ui.row_pressed, row_remove = Ui.row_remove,
})
local sell_point: any = nil
local sell_rows: { any } = {}
local open_sell: (point: any) -> ()

local function is_top(point: any, water: string): boolean
    return Market.top_buyer(day, water :: any, SellPoints.ids()) == point.id
end

-- What this buyer pays per water today: their own rate, more where they are the day's
-- top buyer.
local function mods_for(point: any): { salt: number, fresh: number }
    local function rate(water: string): number
        return point.buyer_mod * (if is_top(point, water) then Tuning.TOP_BONUS else 1)
    end
    return { salt = rate("salt"), fresh = rate("fresh") }
end

local function count_sold(fish: { any })
    for _, f in fish do
        local t = tally[f.species] or { caught = 0, sold = 0 }
        t.sold += 1
        tally[f.species] = t
    end
end

-- Sells everything the quote lists (one water with `only`). True when money changed hands.
local function sell_all(point: any, only: string?, why: string): boolean
    local q = Sell.quote(cooler, market, mods_for(point), day, only :: any)
    local sold = {}
    for _, line in q.lines do table.insert(sold, line.fish) end
    local paid, err = Sell.commit(cooler, market, mods_for(point), day, World.pay, only :: any)
    if not paid then
        if err ~= "empty" then log("no sale at " .. point.id .. ": " .. tostring(err)) end
        return false
    end
    count_sold(sold)
    log(string.format("sold n=%d total=%d at=%s (%s)", #sold, paid, point.id, why))
    save()
    return true
end

local function on_sell_pick(row: number)
    local r, point = sell_rows[row], sell_point
    log(string.format("sell pick row=%d kind=%s", row, tostring(r and r.kind)))
    list_mode = nil   -- a pick closes the list; it is opened again where it should stay
    if not r or not point then return end
    if r.kind == "all" then
        sell_all(point, nil, "sell all")
    elseif r.kind == "fish" then
        local paid, fish = Sell.commit_one(cooler, market, mods_for(point), day, World.pay, r.index)
        if paid then
            count_sold({ fish })
            log(string.format("sold n=1 total=%d at=%s (one fish)", paid, point.id))
            save()
        else
            log("no sale at " .. point.id .. ": " .. tostring(fish))
        end
        if cooler:count() > 0 then open_sell(point) end
    end
end

-- The SELL FISH press. A buyer paying the day's top price for a water takes every fish of
-- that water at once, as the game's own buyers do with goods at HIGHEST; the list opens
-- for what is left.
open_sell = function(point: any)
    close_list()
    sell_point = point
    for _, water in { "salt", "fresh" } do
        if is_top(point, water) then sell_all(point, water, "top price, " .. water) end
    end
    if cooler:count() == 0 then return end
    sell_rows = SellScreen.rows(Sell.quote(cooler, market, mods_for(point), day))
    if Ui.list_open(sell_rows, on_sell_pick, function()
        list_mode = nil
        log("sell list closed")
    end) then
        list_mode = "sell"
        log(string.format("sell list open at=%s rows=%d", point.id, #sell_rows))
    else
        -- the game would not lend the list: sell the lot rather than nothing
        log("sell list did not open")
        sell_all(point, nil, "no list")
    end
end

-- TEMPORARY (mapping new buyers; remove before release): says once who the player faces.
local faced: string? = nil

local function face_log()
    local target = if ped then Ui.focus_target(ped) else nil
    if target == faced then return end
    faced = target
    if not target then return end
    local x, y, z = World.player_pos(target)
    if x and y and z then
        log(string.format("facing model=%s at %.2f, %.2f, %.2f", tostring(World.model(target)), x, y, z))
    end
end

local function sell_tick(dt: number)
    if not loaded then return end
    face_log()
    local point = buyers:tick(dt, ped, in_mission)
    if point then
        log("SELL FISH pressed at " .. point.id)
        if cooler:count() == 0 then
            log("nothing to sell")
        elseif not World.wallet_ready() then
            log("no sale: the wallet call is not available")
        else
            open_sell(point)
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
    if fish and FishHand.is_ours(fish) then fish, model = nil, nil end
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
    sell_tick(dt)
end)

vise.on_unload(function()
    Ui.close_all()
    -- the fish in the hand is not in the save: back into the cooler when there is room
    buyers:cleanup()
    entity_prompts_drop()
    CoolerStore.cancel()
    CoolerTake.cancel()
    for i = #out, 1, -1 do
        local e = out[i]
        if not select(2, pcall(store_fish, e, "reload")) then e.h:remove() end
    end
    CoolerProp.remove()
end)

log("Reel Leonida " .. VERSION .. " loaded")
