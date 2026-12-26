-- reel_leonida.luau: Reel Leonida, a fishing overhaul for GTA VI story mode.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- 0.1 "Keep & Sell", first part: a kept fish goes into your hand, you store it in a cooler
-- you can set down, look into and carry, and saves. Selling comes with the buyers (game/buyers).
--
-- This file only wires the modules in scripts/lib/reel_leonida together.
-- Log lines start with [reel].

local Tuning = require("reel_leonida/data/tuning")
local Carry = require("reel_leonida/data/carry")
local Species = require("reel_leonida/data/species")
local Fishing = require("reel_leonida/game/fishing")
local World = require("reel_leonida/game/world")
local Ui = require("reel_leonida/game/ui")
local CoolerProp = require("reel_leonida/game/cooler_prop")
local CoolerHome = require("reel_leonida/game/cooler_home")
local NewStory = require("reel_leonida/game/new_story")
local Guard = require("reel_leonida/game/guard")
local FishHand = require("reel_leonida/game/fish_hand")
local FishSway = require("reel_leonida/game/fish_sway")
local CoolerStore = require("reel_leonida/game/cooler_store")
local CoolerTake = require("reel_leonida/game/cooler_take")
local FishTap = require("reel_leonida/catch/fish_tap")
local Weight = require("reel_leonida/catch/weight")
local Flow = require("reel_leonida/catch/flow")
local Fish = require("reel_leonida/inventory/fish")
local Cooler = require("reel_leonida/inventory/cooler")
local Freshness = require("reel_leonida/inventory/freshness")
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
local BuyerCard = require("reel_leonida/ui/buyer_card")

local VERSION = "0.1.0-dev"
local PLUGIN_WAIT = 20.0    -- seconds to wait for fish-tap before saying it is missing

local function log(s: string) vise.log("[reel] " .. s) end


-- ---------------------------------------------------------------- state

local store = Store.new()
local cooler = Cooler.new(Tuning.COOLER_CAPACITY)
local market = Market.new(nil, SellPoints.ids(), SellPoints.home_waters())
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

-- The cooler's one line, on Y, like a safe's (in game, 2026-12-20): tap for what is inside,
-- hold to pick it up. It reads COOLER (n/12), or STOW <FISH> while a fish is in the hand.
-- A car-trunk pair (PICK UP on Y, STORAGE on X) was tried first: the game hides the trunk's
-- X line while the rod is out, and X then kicks the cooler.
local cooler_prompt: number? = nil
local store_text = ""
local tap_hold = TapHold.new(Tuning.HOLD_TO_CARRY)
-- A second line for the pick-up was looked for the same day and not found: an entity
-- interaction with the game's Pick Up entry never drew, and the game's own pick-up shows
-- only on a cooler that has been carried. So PICK UP COOLER is also the list's last row.
local cooler_locked = false   -- the cooler's pick-up is off while a fish is in the hand
-- One cooler, and it stays where it is left (2026-12-20). Where that is:
-- { x, y, z, heading }, "carried", or nil when the player has not had a cooler yet (the
-- first one turns up beside them when the rod comes out). In the save.
local cooler_at: any = nil
local cooler_blip: number? = nil
local follow_wait, moved_save, fasten_wait = 0.0, 0.0, 0.0
local ride_wait, riding = 0.0, false
-- Loading the carried cooler into a vehicle (in game, 2026-12-20: a trunk interaction with
-- the cooler in hand, the trunk opening, not a put-down from a distance). FIRST TRY.
local trunk_wait = 0.0
local load_save = 0.0
-- After a restart of the game the cooler goes to the player's own vehicle (game/cooler_home).
local saved_session: string? = nil   -- the run of the game that wrote the save
-- The cooler went with its vehicle when the game took the vehicle away: it is nowhere until a
-- vehicle of the player's is out again (called back, taken from a garage), however long.
local home_with_vehicle = false
local home_state = "wait"            -- "wait" (which run is this?), "seek" (the vehicle), "done"
local home_wait, home_for, home_said = 0.0, 0.0, ""
local load_fresh = false             -- a save was just read and its cooler has not been seen or placed yet
local trunk_why: string? = nil
local trunk_spot: any? = nil       -- the vehicle the player stands behind, cooler in hand
local trunk_prompt: number? = nil
local trunk_run: any? = nil        -- { spot, t, stage } while the cooler is going in
-- Fitted in game 2026-12-20: the walking hand on the raised handle.
local COOLER_DROP = { 0.0, -0.04, -0.33 }
local drop_sent = false
local COOLER_STYLE, COOLER_SPRITE = 0x57D0392D, 0xE4E77D1E   -- the game's safehouse stash icon
local list_mode: string? = nil     -- "inside" while the list is open
local list_rows: { any } = {}
local list_page = 1

-- The fish out of the cooler: in a hand, on their way there, or put down near by. Each is
-- { rec = the fish record, h = its game/fish_hand object }. They are not in the save; a
-- reload puts them back into the cooler while there is room.
local out: { any } = {}
local storing_entry: any? = nil    -- the one the character is putting into the cooler
local taking_entry: any? = nil     -- the one the character is reaching into the cooler for
local idles_off = false            -- the player's idle motions are switched off (fish in hand)
local idle_t = 0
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

-- The cooler's place for the save; in a vehicle it also names the vehicle, so that a reload
-- of the mod finds it there again.
local function cooler_place(): any
    local at = cooler_at
    if type(at) ~= "table" then return at end
    return { x = at.x, y = at.y, z = at.z, heading = at.heading, veh = CoolerProp.load_record() }
end

-- Fish the game holds in a vehicle's storage with no fish in the world for them: after a
-- restart or a load the game brings the stored item back by itself, and makes the fish again
-- when it is taken out. Their records wait here until then (oldest first).
local stored: { any } = {}
-- The save holds 4096 bytes and a fish takes about 90: twelve waiting records at most, the
-- oldest dropped first. A record whose vehicle is gone for good waits until then.
local STORED_MOST = 12
local carcass_done: { [string]: boolean } = {}

-- The fish lying in vehicles, for the save: `where` names the vehicle, the fish object and
-- its model, so that a reload of the mod finds the same fish again.
local function stowed_list(): { any }
    local list = {}
    for _, rec in stored do table.insert(list, { where = "", fish = rec }) end
    for _, e in out do
        local h = e.h:entity()
        if e.veh and h and e.h:state() == "ground" then
            table.insert(list, { where = table.concat({ FishHand.handle_text(e.veh), FishHand.handle_text(h), e.h:model_text() }, ";"), fish = e.rec })
        end
    end
    return list
end

local function save()
    if not loaded then return end
    local ok, why = store:write({
        version = Save.VERSION,
        cooler = { capacity = cooler.capacity, fish = cooler:list(), at = cooler_place() },
        session = CoolerHome.session(0) or saved_session,
        stowed = stowed_list(),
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
    if from_cooler and p and s and box and not CoolerStore.busy() and CoolerTake.begin(p, box, CoolerProp.loaded()) then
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
    if p and box and e and CoolerStore.begin(p, box, e, CoolerProp.loaded()) then
        storing_entry = entry
        log("storing: walking to the cooler")
        return
    end
    store_fish(entry, "stored by hand, no motion")
end

-- The vehicle a let-go fish lies in or on, by a ray straight down through it (vehicles only).
local function vehicle_under(e: any): string?
    local h = e.h:entity()
    local x, y, z = e.h:pos()
    if not (h and x and y and z) then return nil end
    local okr, ray = pcall(vise.native.call, "SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE",
        "v3,v3,i32,h,i32->i32", x, y, z + 1.5, x, y, z - 1.0, 2, h, 7)
    if not okr or type(ray) ~= "number" then return nil end
    local hit, at, normal, ent = buffer.create(16), buffer.create(32), buffer.create(32), buffer.create(32)
    pcall(vise.native.call, "SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", ray, hit, at, normal, ent, false)
    if buffer.readu32(hit, 0) == 0 then return nil end
    local veh = buffer.readstring(ent, 0, 16)
    if veh == string.rep("\0", 16) then return nil end
    if select(2, pcall(vise.native.call, "ENTITY::IS_ENTITY_A_VEHICLE", "h->b", veh)) ~= true then return nil end
    return veh
end

-- A fish lying in a vehicle is taken out through the game's own STORAGE list, where it has a
-- row of its own (plugins/fish-carry). The mod puts no line of its own on it.

-- TEMPORARY research (2026-12-20): what inventory item the game ties to an entity lying in a
-- vehicle. Reads only. ENTITY::_GET_INFO_FOR_ITEM_ON_ENTITY (entity, out inventory id, out
-- item id): argument shape read from the game (handler image+0x03E85C80).
local function item_research(tag: string, h: string?, veh: string?)
    if not h then return end
    local inv, guid = buffer.create(16), buffer.create(64)
    local ok = pcall(vise.native.call, "ENTITY::_GET_INFO_FOR_ITEM_ON_ENTITY", "h,buf,buf->", h, inv, guid)
    local t = table.create(32)
    for k = 0, 31 do t[k + 1] = string.format("%02x", buffer.readu8(guid, k)) end
    local vinv: any = nil
    if veh then vinv = select(2, pcall(vise.native.call, "INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_VEHICLE", "h->i32", veh)) end
    log(string.format("research: item on %s: asked %s, inventory %d, item id %s, vehicle inventory %s",
        tag, tostring(ok), buffer.readi32(inv, 0), table.concat(t), tostring(vinv)))
end

-- TEMPORARY research (2026-12-20): the game's own STOW takes a carried fish into a trunk and
-- will not give it back. For 20 s after a fish leaves the hand: is it still in the world, where.
local let_go_watch: any? = nil
local other_held: string? = nil      -- TEMPORARY research: the last carried animal that is not a fish of the mod
local other_watch: any? = nil
local function let_go_research(dt: number)
    local o = other_watch
    if o then
        o.t += dt
        if o.t >= o.n * 3.0 then
            o.n += 1
            local there = select(2, pcall(vise.native.call, "ENTITY::DOES_ENTITY_EXIST", "h->b", o.h))
            if there == true then item_research("let-go other animal", o.h, nil) else log("research: other animal is gone") end
            if o.n > 4 then other_watch = nil end
        end
    end
    local w = let_go_watch
    if not w then return end
    w.t += dt
    if w.t < w.n * 2.0 then return end
    w.n += 1
    local h = w.e.h:entity()
    local exists = if h then select(2, pcall(vise.native.call, "ENTITY::DOES_ENTITY_EXIST", "h->b", h)) else nil
    local fx, fy, fz = w.e.h:pos()
    local px, py, pz = nil, nil, nil
    if ped then px, py, pz = World.player_pos(ped) end
    log(string.format("research: let-go fish after %.0f s: state %s, handle %s, exists %s, at %s %s %s, player %s %s %s, carried now %s",
        w.t, tostring(w.e.h:state()), if h then "yes" else "none", tostring(exists), tostring(fx), tostring(fy), tostring(fz),
        tostring(px), tostring(py), tostring(pz), tostring(ped and FishHand.carried(ped) ~= nil)))
    if exists == true then item_research("let-go " .. tostring(w.e.rec and w.e.rec.species), h, w.e.veh) end
    if w.n > 10 then let_go_watch = nil end
end

local function hand_tick(dt: number)
    let_go_research(dt)
    -- TEMPORARY research (Num 5): a dead green iguana at the player's feet
    FishHand.research_tick(dt)
    if ped and select(2, pcall(vise.input.just_pressed, "NUMPAD5")) == true then
        log("test key: dead iguana asked for, " .. tostring(FishHand.research_carcass(ped, "0xF5AFAB9D3DC3D199"))) -- vise-validate: model-hash
    end
    local store_said = CoolerStore.tick(dt)
    local se = storing_entry
    if store_said == "stored" and se then
        se.h:release()   -- the store has removed the fish itself
        if not store_fish(se, "stored by hand") then forget(se) end
    elseif store_said == "failed" then
        storing_entry = nil
        log("storing: could not get to the cooler, or the fish or the cooler went away")
    elseif store_said == "done" then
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
            if e.veh then
                e.veh, e.veh_wait = nil, nil
                save()   -- no longer a fish lying in a vehicle
            end
        elseif event == "let_go" then
            log("fish put down or thrown")
            let_go_watch = { e = e, t = 0.0, n = 0 }   -- TEMPORARY research: where a fish stowed in a trunk goes
        elseif event == "lost" then
            if e.veh then
                -- it lay in a vehicle: the game still holds its item in that storage
                log("a fish in a vehicle is gone from the world: its record waits for the storage, " .. Fish.weight_text(e.rec))
                table.insert(stored, e.rec)
                while #stored > STORED_MOST do table.remove(stored, 1) end
                forget(e)
                save()
            else
                log("a fish out of the cooler is gone from the world")
                if not store_fish(e, "lost") then forget(e) end
            end
        end
        if out[i] == e and e.h:state() ~= "ground" then
            e.veh, e.veh_wait = nil, nil
        elseif out[i] == e and not e.veh then
            -- A fish the game has stowed in a vehicle is still in the world, lying in it (log,
            -- 2026-12-20): a ray down through it finds the vehicle. Looked for one second after
            -- it left the hand, then every three.
            e.veh_wait = (e.veh_wait or 1.0) - dt
            if e.veh_wait <= 0 then
                e.veh_wait = 3.0
                e.veh = vehicle_under(e)
                if e.veh then
                    log("fish lies in a vehicle: " .. Fish.weight_text(e.rec))
                    item_research("stowed fish", e.h:entity(), e.veh)
                    e.h:keep()
                    save()
                end
            end
        end
        if out[i] == e and e.h:state() == "ground" and not e.veh then
            local fx, fy = e.h:pos()
            if fx and fy and px and py and (fx - px) ^ 2 + (fy - py) ^ 2 > Tuning.FISH_LEFT ^ 2 then
                log("let go " .. Fish.weight_text(e.rec) .. " (left behind)")
                forget(e)
                e.h:remove()
            end
        end
    end
    -- The fish in the hand hangs straight and swings; not while the game plays its own
    -- motion on it (into or out of the cooler).
    local in_hand = fish_to_store()
    local held = if storing_entry == nil and taking_entry == nil then in_hand else nil
    -- The iguana's hold hangs a fish head down with a curl, which is its look (in game,
    -- 2026-12-20: "this just looks better"); the fitted holds are the ones that kink it.
    local pick = if held then held.h:carry() else nil
    FishSway.step(dt, p, if held and pick and pick.kind == "fitted" then held.h:entity() else nil)
    -- A man carrying a dead animal does not scratch his face or cross his arms; with a fish
    -- he did (in game, 2026-12-20). The game's own switch for those idle motions, off while a
    -- fish is in the hand. Asked again every second in case the game put it back.
    idle_t += dt
    local want_off = in_hand ~= nil
    if p and (want_off ~= idles_off or (want_off and idle_t > 1)) then
        idle_t = 0
        World.idle_motions(p, not want_off)
        if want_off ~= idles_off then log(if want_off then "idle motions off (fish in hand)" else "idle motions back on") end
        idles_off = want_off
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
        est = Price.quote({ oz = v.weight.weight_oz }, s, 1.0, market:reference())
    end
    local title, body, prompt = CatchCard.text(v, cooler, est)
    -- Nothing but the prompt is drawn: the game's own card names the fish and its weight,
    -- and the mod adds no lines of text of its own to the screen.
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
                if other_held then other_watch, other_held = { h = other_held, t = 0.0, n = 1 }, nil end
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
                other_held = flow and flow.held
                if other_held then item_research("other animal in hand", other_held, nil) end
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

-- A fish in the hand that the mod did not make and that carries an item of the game's
-- storage came out of a vehicle's storage after a restart or a load: the game made it from
-- the stored item. It becomes one of the mod's fish again, with the record that waited for
-- it (the oldest of its species). A fresh catch carries no item (in game, 2026-12-20).
local storage_asked: string? = nil
local function from_storage(fish: string, model: string): boolean
    if fish == storage_asked then return false end
    storage_asked = fish
    local sp = Species.by_id[model]
    if not sp then return false end
    local inv, guid = buffer.create(16), buffer.create(64)
    if not pcall(vise.native.call, "ENTITY::_GET_INFO_FOR_ITEM_ON_ENTITY", "h,buf,buf->", fish, inv, guid) then return false end
    local has_item = false
    for k = 0, 15 do
        if buffer.readu8(guid, k) ~= 0 then has_item = true break end
    end
    local at: number? = nil
    for i, rec in stored do
        if rec.species == sp.model then at = i break end
    end
    log(string.format("storage: a %s in the hand that is not the mod's: item %s (inventory %d), record waiting %s",
        sp.name, tostring(has_item), buffer.readi32(inv, 0), tostring(at ~= nil)))
    if not (has_item and at) then return false end
    local h = FishHand.adopt(fish, sp.id, tostring(select(2, pcall(vise.native.call, "ENTITY::GET_ENTITY_MODEL", "h->u64", fish))))
    if not h then return false end
    local rec = table.remove(stored, at)
    table.insert(out, { rec = rec, h = h })
    log("storage: taken out of a vehicle's storage, " .. Fish.weight_text(rec))
    save()
    return true
end

-- Fish spoil with the game's clock: slowest on ice in the cooler, faster in a vehicle's
-- storage, fastest loose (inventory/freshness).
local clock_was: any = nil
local function spoil_tick(clock: any)
    local hours = Freshness.hours_passed(clock_was, clock)
    clock_was = clock
    if hours <= 0 or not loaded then return end
    local turned = 0
    for _, f in cooler.fish do
        if Freshness.pass(f, "cooler", hours) then turned += 1 end
    end
    for _, e in out do
        if Freshness.pass(e.rec, if e.veh then "trunk" else "loose", hours) then
            turned += 1
            log(string.format("%s is now %s", Fish.weight_text(e.rec), Freshness.name(e.rec)))
        end
    end
    for _, rec in stored do
        if Freshness.pass(rec, "trunk", hours) then turned += 1 end
    end
    if turned > 0 then
        log(string.format("freshness: %d fish changed grade after %.2f game hours", turned, hours))
        save()
    end
end

local function take_state(state: any)
    clock_was = nil
    cooler = Cooler.new(state.cooler.capacity, state.cooler.fish)
    cooler_at = state.cooler.at
    saved_session, home_state, home_with_vehicle = state.session, "wait", false
    load_fresh = state.cooler.at ~= nil
    if type(cooler_at) == "table" and cooler_at.veh then
        log("cooler was in a vehicle: " .. (if CoolerProp.restore_load(cooler_at.veh) then "that vehicle is still here" else "that vehicle is gone, cooler at its last place"))
    end
    -- Fish that lay in a vehicle: found again by their handles (a reload of the mod). After a
    -- restart of the game or a load they are items in the game's storage, which the game
    -- brings back itself: their records wait in `stored` for the fish to be taken out.
    stored = {}
    for _, s in state.stowed or {} do
        local f = string.split(tostring(s.where), ";")
        local veh, fh = FishHand.handle_from(f[1] or ""), FishHand.handle_from(f[2] or "")
        local sp = Species.by_model[s.fish.species]
        local h = if veh and fh and sp then FishHand.adopt(fh, sp.id, f[3] or "") else nil
        if h then
            table.insert(out, { rec = s.fish, h = h, veh = veh })
            log("fish still lies in its vehicle: " .. Fish.weight_text(s.fish))
        elseif sp then
            table.insert(stored, s.fish)
            carcass_done[s.fish.species] = nil   -- its storage row needs its name and table again
            log("a fish that lay in a vehicle is in the game's storage: " .. Fish.weight_text(s.fish))
        end
    end
    while #stored > STORED_MOST do table.remove(stored, 1) end
    market = Market.new(state.market, SellPoints.ids(), SellPoints.home_waters())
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
local cooler_is: (at: any) -> ()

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
        if p and not cooler_locked then carry_cooler(p) end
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
        cooler_is("carried")
        log("cooler picked up")
    else
        log("cooler could not be picked up")
    end
end

local function storage_text(): string
    local entry = fish_to_store()
    if entry and cooler:free() > 0 then
        local sp = Species.by_model[entry.rec.species]
        return "STOW " .. string.upper(if sp then sp.name else "fish")
    end
    return string.format("COOLER (%d/%d)", cooler:count(), cooler.capacity)
end

local function prompt_cooler()
    drop_cooler_prompt()
    local h = CoolerProp.entity()
    if not h then return end
    store_text = storage_text()
    -- On the cooler itself, so it goes where the cooler goes (a boat's deck). It rides up
    -- with the lid while the lid moves, so it is taken away for those motions (cooler_tick).
    cooler_prompt = Ui.prompt_on(h, store_text)
    if not cooler_prompt then log("the cooler's prompt was not made") end
end

-- Notes where the cooler is (or that it is in the hands) and saves when that has changed.
local cooler_icon_for: any = false
local function cooler_icon(at: any)
    -- no icon while the cooler rides in the vehicle the player is in (in game, 2026-12-20:
    -- "do we want the icon riding around all the time?")
    if type(at) == "table" and riding and (CoolerProp.loaded() or CoolerProp.fastened()) then at = "riding" end
    if cooler_icon_for == at then return end
    cooler_icon_for = at
    if cooler_blip then Ui.blip_remove(cooler_blip) end
    cooler_blip = nil
    if type(at) == "table" then
        cooler_blip = Ui.blip(at.x, at.y, at.z, "Cooler", COOLER_STYLE, COOLER_SPRITE)
        log("cooler icon " .. (if cooler_blip then "shown" else "REFUSED"))
    end
end

cooler_is = function(at: any)
    local was = cooler_at
    local same = was == at
    if type(was) == "table" and type(at) == "table" then
        same = (was.x - at.x) ^ 2 + (was.y - at.y) ^ 2 + (was.z - at.z) ^ 2 < 0.25 ^ 2
    end
    cooler_at = at
    cooler_icon(at)
    if not same then save() end
end

local function cooler_seen()
    local x, y, z = CoolerProp.pos()
    if x and y and z then cooler_is({ x = x, y = y, z = z, heading = CoolerProp.heading() or 0 }) end
end

-- True while the cooler's place after a load is still being settled: nothing is made meanwhile.
-- After a restart the cooler is in the player's own vehicle wherever it was left, the ground
-- included. FIRST TRY 2026-12-21, unseen in game.
local HOME_GIVE_UP = 20.0   -- seconds beside a vehicle of the player's that takes no cooler (a guess)
local function cooler_homing(dt: number, p: string, state: string): boolean
    if home_state == "done" then return false end
    if state ~= "none" then
        home_state = "done"
        return false
    end
    if home_state == "wait" then
        local again = CoolerHome.restarted(saved_session, CoolerHome.session(dt))
        if again == nil then
            if CoolerHome.waited() < 3.0 then return true end
            log("cooler: fish-carry does not say which run of the game this is; it stays where the save has it")
            home_state = "done"
            return false
        end
        if not again or cooler_at == nil then
            log(if again then "cooler: the game was restarted, no cooler yet" else "cooler: same run of the game, it stays where it was")
            home_state = "done"
            if again then save() end
            return false
        end
        home_state, home_wait, home_for, home_said = "seek", 0.0, 0.0, ""
        log("cooler: the game was restarted, it goes to the player's own vehicle")
    end
    if in_mission then return true end   -- a mission's vehicles are kept by the game too: wait it out
    home_wait -= dt
    home_for += dt
    if home_wait > 0 then return true end
    home_wait = if home_with_vehicle then 2.0 else 1.0
    local own, said = CoolerHome.find(p)
    if said ~= home_said then
        home_said = said
        log("cooler: looking for the player's vehicle: " .. said)
    end
    -- the nearest of the player's vehicles that takes a cooler (a boat or a bike does not)
    for _, veh in own do
        local ok, why = CoolerProp.load_into(veh)
        local x, y, z = World.player_pos(veh)
        log(string.format("cooler: a vehicle of the player's %s it (%s)", if ok then "takes" else "does not take", why))
        if ok and x and y and z then
            cooler_at = { x = x, y = y, z = z, heading = 0 }
            home_state = "done"
            load_fresh, home_with_vehicle = false, false
            save()
            return false
        end
    end
    -- With none of the player's vehicles out (a load indoors, say) the cooler waits, out of the
    -- world, for one to show: after a load it is always in the player's vehicle. Only when the
    -- vehicle that is there has no trunk (a bike, a boat) does it come down beside the player.
    if #own == 0 then
        home_for = 0.0
        return true
    end
    if home_with_vehicle or home_for < HOME_GIVE_UP then return true end
    log("cooler: the player's vehicle has no place for it, set down beside the player")
    cooler_at = "carried"
    home_state = "done"
    load_fresh = false
    return false
end

local function cooler_tick(dt: number)
    local p = ped
    local event = CoolerProp.tick(dt, p)
    if event == "found" then
        load_fresh = false
        prompt_cooler()
        if loaded then cooler_seen() end
        log("cooler is down")
    elseif event == "picked_up" then
        close_list()
        drop_cooler_prompt()
        if loaded then cooler_is("carried") end
        log("cooler picked up with the game's own prompt")
    elseif event == "put_down" then
        prompt_cooler()
        local said = if p then CoolerProp.try_load(p) else nil
        if said then log(said) end
        if loaded then cooler_seen() end
        log("cooler put down")
    elseif event == "lost" then
        drop_cooler_prompt()
        close_list()
        -- not where it was left, or never came: the next rod out brings a new one
        -- (to come: a replacement from the Ammu-Nation counter instead)
        -- Right after a load the save's cooler is simply not in the world that was loaded (a
        -- load from the pause menu rebuilds the world, seen 2026-12-21: the cooler was dropped
        -- here before its place was settled). It then goes to the player's own vehicle, as
        -- after a restart of the game.
        if loaded and load_fresh and cooler_at ~= nil then
            load_fresh = false
            home_state, home_wait, home_for, home_said = "seek", 0.0, 0.0, ""
            log("cooler is not in the loaded world: it goes to the player's own vehicle")
        else
            if loaded then cooler_is(nil) end
            log("cooler is gone from the world")
        end
    end
    if not p or in_mission or not loaded then return end

    -- With a fish in the hand the cooler is not for picking up: X there stows the fish.
    local fish_held = fish_to_store() ~= nil
    if fish_held ~= cooler_locked then
        cooler_locked = fish_held
        CoolerProp.set_pickable(not fish_held)
        log("cooler pick-up " .. (if fish_held then "off (fish in hand)" else "on"))
    end

    local state = CoolerProp.state()
    -- the cooler on its way into a trunk
    local run = trunk_run
    if run then
        run.t += dt
        if run.stage == 0 then
            -- the step to the standing spot beside a bed comes first
            if run.t >= 0.3 then
                -- No hand pull on the way in: the clip pulls with the left hand, and that hand
                -- holds the cooler (in game, 2026-12-20). The door swings by itself.
                local dc: string? = nil
                if dc then
                    -- the hand opens the rear door before the reach
                    run.stage, run.t, run.door = -1, 0.0, dc
                    pcall(vise.anim.play, p, dc, "door_open", { blend_in = 0.2, blend_out = 0.2, auto_request = true })
                else
                    CoolerProp.seat_door(run.spot, true)
                    run.stage, run.t = 1, 0.0
                    pcall(vise.anim.play, p, run.dict, "rf_enter", { blend_in = 0.2, blend_out = 0.0, auto_request = true })
                end
            end
        elseif run.stage == -1 then
            if not run.swung and run.t >= CoolerProp.DOOR_SWING_AT then
                run.swung = true
                CoolerProp.seat_door(run.spot, true)
            end
            if run.t >= CoolerProp.DOOR_OPEN_FOR then
                run.stage, run.t = 1, 0.0
                pcall(vise.anim.play, p, run.dict, "rf_enter", { blend_in = 0.2, blend_out = 0.0, auto_request = true })
            end
        elseif run.stage == 1 and run.t >= run.enter then
            run.stage = 2
            pcall(vise.anim.play, p, run.dict, "rf_base", { blend_in = 0.0, blend_out = 0.3, auto_request = true })
        elseif run.stage == 2 and run.t >= run.in_at then
            run.stage = 3
            log("cooler into the trunk: " .. tostring(CoolerProp.load_now(run.spot)))
            load_save = 3.0   -- saved with its vehicle once it has turned up there
        elseif run.stage == 3 and run.t >= run.done then
            pcall(vise.anim.stop, p, run.dict, "rf_base", 0.3)
            CoolerProp.trunk_lid(run.spot, false, nil)
            trunk_run = nil
        end
        return
    end
    trunk_wait -= dt
    if trunk_wait <= 0 then
        trunk_wait = 0.3
        local spot, why = nil, nil
        if state == "carried" and not riding then spot, why = CoolerProp.trunk_spot(p) end
        if why ~= trunk_why then
            trunk_why = why
            if why then log("trunk: no LOAD COOLER: " .. why) end
        end
        local was = trunk_spot
        if (spot and spot.veh) ~= (was and was.veh) or (spot and spot.key) ~= (was and was.key) then
            if trunk_prompt then Ui.prompt_remove(trunk_prompt) end
            trunk_prompt = if spot then Ui.prompt_on(spot.veh, "LOAD COOLER", spot.pr or 0.0, spot.pa or spot.ahead, spot.pu or (spot.up + 0.4)) else nil
            log("trunk: " .. (if spot then "LOAD COOLER offered (" .. tostring(spot.key) .. "), prompt " .. tostring(trunk_prompt) else "no longer behind a vehicle"))
            if spot then log("research: vehicle bones, " .. CoolerProp.vehicle_bones(spot.veh)) end
        end
        trunk_spot = spot
    end
    local tp = trunk_prompt
    if tp and trunk_spot and Ui.prompt_pressed(tp) then
        Ui.prompt_remove(tp)
        trunk_prompt = nil
        local dict, enter, in_at, done = CoolerProp.stow_clip(trunk_spot)
        trunk_run = { spot = trunk_spot, t = 0.0, stage = 1, dict = dict, enter = enter, in_at = in_at, done = done }
        trunk_spot = nil
        CoolerProp.trunk_lid(trunk_run.spot, true, p, true)   -- a rear door opens after the step
        if CoolerProp.side_step(p, trunk_run.spot) then
            trunk_run.stage = 0
        else
            pcall(vise.anim.play, p, dict, "rf_enter", { blend_in = 0.2, blend_out = 0.0, auto_request = true })
        end
        log("trunk: LOAD COOLER pressed")
        return
    end
    -- TEMPORARY research (Num 9): the cooler on the stash bag's carry and back, to see whether
    -- a trunk offers STOW for that carry (grey for the box and tackle box carries, 2026-12-20).
    if select(2, pcall(vise.input.just_pressed, "NUMPAD9")) == true then
        local duffle = CoolerProp.style() ~= 0xF381087C
        CoolerProp.set_style(if duffle then 0xF381087C else 0x61097DE2)
        drop_sent = false
        log("research: cooler carry " .. (if duffle then "duffle bag" else "tackle box"))
        pcall(vise.subtitle.show, "Cooler carry: " .. (if duffle then "duffle bag" else "tackle box"), 4000)
    end
    if not drop_sent then
        drop_sent = true
        log("cooler in the hand, shift sent " .. tostring(CoolerProp.set_drop(COOLER_DROP[1], COOLER_DROP[2], COOLER_DROP[3])))
    end
    -- TEMPORARY test key (Num 7): the cooler is set down beside the player, wherever it was.
    if select(2, pcall(vise.input.just_pressed, "NUMPAD7")) == true and state ~= "carried" and state ~= "coming" then
        close_list()
        drop_cooler_prompt()
        log("test key: cooler brought to the player, " .. tostring(CoolerProp.place(p, 1.0, true)))
        return
    end
    if CoolerProp.vehicle_gone() then
        -- in game (2026-12-22) the cooler hung in the air where the truck had stood
        close_list()
        drop_cooler_prompt()
        CoolerProp.remove()
        state = "none"
        home_state, home_wait, home_for, home_said = "seek", 2.0, 0.0, ""
        home_with_vehicle = true
        log("cooler: its vehicle is gone from the world, and the cooler with it until a vehicle of the player's is out")
    end
    if cooler_homing(dt, p, state) then return end
    -- The cooler stays where it was left. It is in the world only while the player is near.
    local at = cooler_at
    local px, py = World.player_pos(p)
    if load_save > 0 then
        load_save -= dt
        if load_save <= 0 then save() end
    end
    local back = if state == "none" and px and py then CoolerProp.reload_loaded(px, py, Tuning.COOLER_SHOWN) else nil
    if back ~= nil then
        log("cooler back into its vehicle: " .. tostring(back))
    elseif CoolerProp.loaded() and state == "none" then
        -- its vehicle is out of range: nothing to make until the player is near it
    elseif type(at) == "table" and px and py then
        local d2 = (at.x - px) ^ 2 + (at.y - py) ^ 2
        if state == "none" and d2 < Tuning.COOLER_SHOWN ^ 2 then
            if not CoolerProp.place_at(at.x, at.y, at.z, at.heading) then log("the game did not take the cooler request") end
        elseif state == "down" and d2 > Tuning.COOLER_HIDDEN ^ 2 and not CoolerProp.loaded() and not CoolerProp.fastened() then
            -- (a cooler in a vehicle is never left behind: it was removed 120 m into a drive
            -- because its noted place is not followed while the player is seated, 2026-12-20)
            close_list()
            drop_cooler_prompt()
            CoolerProp.remove()
            log("cooler left behind (it stays where it was set down)")
        end
        cooler_icon(at)   -- after a load
    elseif state == "none" and (at == "carried" or (at == nil and rod_out)) then
        -- it was in the hands when the game was left, or this is the first cooler
        if not CoolerProp.place(p, 1.0, true) then log("the game did not take the cooler request") end
    end

    -- With a fish in hand the cooler's prompt is taken away: in game the KEEP prompt did
    -- not draw on the catch card while the cooler's prompt was up near by (2026-12-18;
    -- whether that is the cause is being tested).
    local holding = flow ~= nil and flow.held ~= nil
    local up = cooler_prompt ~= nil
    local lid_moving = CoolerStore.busy() or CoolerTake.busy()
    -- At a boat's wheel the fastened cooler is in reach, and its line took the press meant
    -- for the boat (in game 2026-12-20): no line while seated in a vehicle.
    ride_wait -= dt
    if ride_wait <= 0 then
        ride_wait = 0.3
        local was_riding = riding
        riding = World.in_vehicle(p)
        if riding ~= was_riding then cooler_icon(cooler_at) end
    end
    if holding and up then
        close_list()
        drop_cooler_prompt()
    elseif (lid_moving or riding) and up then
        if riding then close_list() end
        drop_cooler_prompt()
    elseif not holding and not lid_moving and not riding and not up and state == "down" then
        prompt_cooler()
    end
    if state ~= "down" then return end

    -- A set-down cooler can move (it rides a boat's deck, in game 2026-12-20): its noted
    -- place goes with it. The save is written at most every few seconds.
    follow_wait -= dt
    moved_save -= dt
    fasten_wait -= dt
    if fasten_wait <= 0 then
        fasten_wait = 1.5
        local said = CoolerProp.fasten(p)
        if said then log(said) end
    end
    if follow_wait <= 0 and (cooler_prompt or CoolerProp.loaded() or CoolerProp.fastened()) and not list_mode and not CoolerStore.busy() and not CoolerTake.busy() then
        follow_wait = 0.4
        local x, y, z = CoolerProp.pos()
        if x and y and z then
            local was = cooler_at
            if type(was) == "table" and (x - was.x) ^ 2 + (y - was.y) ^ 2 + (z - was.z) ^ 2 > 2.0 ^ 2 then
                if moved_save <= 0 then
                    moved_save = 5.0
                    cooler_seen()
                else
                    was.x, was.y, was.z = x, y, z   -- kept current for the near/far check
                end
            elseif type(was) == "table" and math.abs(z - was.z) > 0.03 and moved_save <= 0 then
                -- it has settled lower (or higher) than where it was let go: a cooler
                -- brought back at the old height would hang in the air
                moved_save = 5.0
                was.x, was.y, was.z = x, y, z
                save()
            end
        end
    end
    local id = cooler_prompt
    if not id then return end
    local text = storage_text()
    if text ~= store_text then
        Ui.prompt_text(id, text)
        store_text = text
    end
    -- With a fish in the hand the cooler stays put, so the press acts at once.
    local what: string? = nil
    if cooler_locked then
        tap_hold:reset()
        if Ui.prompt_pressed(id) then what = "tap" end
    else
        what = tap_hold:step(dt, Ui.prompt_pressed(id), Ui.prompt_button_down())
    end
    if what == "hold" then
        carry_cooler(p)
    elseif what == "tap" then
        local free_hands_or_full = fish_to_store() == nil or cooler:free() == 0
        if not free_hands_or_full and not CoolerStore.busy() and not CoolerTake.busy() then
            close_list()
            store_by_hand()
        elseif not list_mode then
            list_page = 1
            open_list("inside")
        end
    end
end

-- ---------------------------------------------------------------- selling

local buyers = Buyers.new(SellPoints.list, {
    said = function(id: string, offered: boolean)
        log(if offered then "SELL FISH offered at " .. id else "SELL FISH could not be offered at " .. id .. ": the game took no row")
    end,
    focus = Ui.focus_target, model = World.model, pos = World.player_pos,
    row_add = Ui.row_add, row_pressed = Ui.row_pressed, row_remove = Ui.row_remove,
})
local sell_point: any = nil
local sell_rows: { any } = {}
local open_sell: (point: any) -> ()

-- A buyer at HIGHEST for a water takes every fish of that water at once.
local function is_top(point: any, water: string): boolean
    return market:level(point.id, water :: any, day) == Market.HIGHEST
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
    local asked = #Sell.quote(cooler, market, point, day, only :: any).lines
    local paid, err, gone = Sell.commit(cooler, market, point, day, World.pay_capped, only :: any, World.take_back)
    local sold = gone or {}
    if not paid then
        if err ~= "empty" then log("no sale at " .. point.id .. ": " .. tostring(err)) end
        return false
    end
    count_sold(sold)
    log(string.format("sold n=%d of %d total=%d at=%s (%s)", #sold, asked, paid, point.id, why))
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
        local paid, fish = Sell.commit_one(cooler, market, point, day, World.pay_capped, r.index, World.take_back)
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
    sell_rows = SellScreen.rows(Sell.quote(cooler, market, point, day))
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

-- The cooler counts as brought along when it is in the hand, or stands (or rides in a vehicle)
-- within this many metres (in game, 2026-12-20: selling only counts fish you bring).
local COOLER_WITH_YOU = 50.0
local function cooler_with_you(): boolean
    local at = cooler_at
    if CoolerProp.state() == "carried" or type(at) ~= "table" or not ped then return true end
    local cx, cy, cz = CoolerProp.pos()
    if not (cx and cy and cz) then cx, cy, cz = at.x, at.y, at.z end   -- not in the world: its noted place
    local px, py, pz = World.player_pos(ped)
    if not (cx and cy and cz and px and py and pz) then return true end
    return (cx - px) ^ 2 + (cy - py) ^ 2 + (cz - pz) ^ 2 <= COOLER_WITH_YOU ^ 2
end

local function sell_tick(dt: number)
    if not loaded then return end
    face_log()
    local point = buyers:tick(dt, ped, in_mission)
    if point then
        log("SELL FISH pressed at " .. point.id)
        if cooler:count() == 0 then
            log("nothing to sell")
        elseif not cooler_with_you() then
            log("nothing to sell: the cooler is not here")
        elseif not World.wallet_ready() then
            log("no sale: the wallet call is not available")
        else
            open_sell(point)
        end
    end
end

-- ---------------------------------------------------------------- buyer map cards

-- Each buyer with a map card of its own gets the buyer card's words in it: what the catch
-- (the cooler and the fish in the hand) would fetch there by water, and the buyer's demand
-- levels. Rebuilt once a second; the labels are only written when the words change.
local card_wait = 0.0
local card_shown: { [string]: string } = {}
-- While there are fish to sell (in the hand, or in the cooler when it is with you), the
-- map icon of every buyer who would take some of them changes, the way the game marks the
-- people who buy what you carry (a stolen car, a stash bag): the bar's own icon, the one
-- its price card opens from, takes the look of the game's buyers with the fishing icon,
-- and the best payer's is drawn larger. With nothing to sell every icon is the bar's own
-- again. A buyer whose own icon cannot be had (no known place key) is not marked: a pin of
-- the mod's would sit on top of the place's own. FIRST TRY (2026-12-23), unseen in game.
local BUYER_STYLE, BUYER_SPRITE = 0x36E3B796, 0x59DE5C6C   -- BLIP_STYLE_FENCE_PAWN, BLIP_AMBIENT_ACTIVITY_FISHING
local BEST_SCALE, OTHER_SCALE = 1.25, 1.0
local buyer_own: { [string]: { blip: number, style: number } } = {}   -- the places' own icons, restyled
local buyer_key = ""
local buyer_again = 0.0

-- The place's own map icon: the game keeps one per place, under the place's key, which is
-- the text key of its name (read in a recording of the map, 2026-12-20). Shape of the
-- native read from the game ("u32->i32"; a key the game has no place for answers 0 and
-- makes nothing). Nil when the game has none under these keys.
-- research switch: the location asks below have not run in the game yet
local ICON_ASKS = true
local function own_blip(point: any, said: boolean?): number?
    local icon = point.icon
    if not icon then return nil end
    -- research: the name keys were not location keys (2026-12-23, every one answered 0), so
    -- the game is asked which location goes with each name key and with the place's style
    local tries: { number } = table.clone(icon.keys)
    local asks: { number } = table.clone(icon.keys)
    table.insert(asks, icon.style)
    if not ICON_ASKS then asks = {} end
    for _, ask in asks do
        local ok, found = pcall(vise.native.call, "MISC::_FIND_BLIP_LOCATION", "u32->u32", ask)
        local slot_ok, name = pcall(vise.native.call, "MISC::_GET_BLIP_NAME_FOR_LOCATION_SLOT", "u32,i32->u32", ask, 0)
        if said then
            log(string.format("buyer icon: %s ask %08X: location %s (%s), name of slot 0 %s (%s)", point.id, ask,
                if type(found) == "number" then string.format("%08X", found) else tostring(found), tostring(ok),
                if type(name) == "number" then string.format("%08X", name) else tostring(name), tostring(slot_ok)))
        end
        if ok and type(found) == "number" and found ~= 0 then table.insert(tries, found) end
    end
    for _, key in tries do
        local ok, blip = pcall(vise.native.call, "MAP::_GET_OR_CREATE_BLIP_FOR_LOCATION", "u32->i32", key)
        local there: any, bx: any, by: any = nil, nil, nil
        if ok and type(blip) == "number" and blip ~= 0 then
            there = select(2, pcall(vise.native.call, "MAP::DOES_BLIP_EXIST", "i32->b", blip))
            local _
            _, bx, by = pcall(vise.native.call, "MAP::GET_BLIP_COORDS", "i32->v3", blip)
        end
        -- research: what the game answers for each place key, until the icons are seen working
        if said and type(blip) == "number" and blip ~= 0 then
            log(string.format("buyer icon: %s key %08X: call %s, icon %s, exists %s, at %s %s (buyer at %.0f %.0f)",
                point.id, key, tostring(ok), tostring(blip), tostring(there), tostring(bx), tostring(by), point.x, point.y))
        end
        -- only the icon that stands at the buyer's place is the place's own
        if there == true and type(bx) == "number" and type(by) == "number"
            and (bx - point.x) ^ 2 + (by - point.y) ^ 2 < 150 ^ 2 then
            return blip
        end
    end
    return nil
end

local function buyer_icons_off()
    for id, o in buyer_own do
        local back = select(2, pcall(vise.native.call, "MAP::_BLIP_SET_STYLE", "i32,u32->b", o.blip, o.style))
        pcall(vise.native.call, "HUD::SET_BLIP_SCALE", "i32,f32->b", o.blip, 1.0)
        log(string.format("buyer icon: %s is the place's own again (%s)", id, tostring(back)))
    end
    buyer_own, buyer_key = {}, ""
end

local function best_buyer_icon(catch: any, dt: number?)
    local takers: { any } = {}
    local best: any, best_total = nil, 0
    if not in_mission then
        for _, point in SellPoints.list do
            local total = Sell.quote(catch, market, point, day).total
            if total > 0 then table.insert(takers, point) end
            if total > best_total then best, best_total = point, total end
        end
    end
    local ids: { string } = {}
    for _, point in takers do table.insert(ids, point.id) end
    local key = table.concat(ids, ",") .. ">" .. (if best then best.id else "")
    -- the game makes its icons again now and then (a load, the map): looked at every 10 s
    buyer_again -= dt or 1.0
    if key == buyer_key and (key == ">" or buyer_again > 0) then return end
    local said = key ~= buyer_key
    buyer_icons_off()
    buyer_key, buyer_again = key, 10.0
    local own, pins = 0, 0
    for _, point in takers do
        local scale = if point == best then BEST_SCALE else OTHER_SCALE
        local blip = own_blip(point, said)
        if blip then
            local styled = select(2, pcall(vise.native.call, "MAP::_BLIP_SET_STYLE", "i32,u32->b", blip, BUYER_STYLE))
            pcall(vise.native.call, "MAP::SET_BLIP_SPRITE", "i32,u32,b->", blip, BUYER_SPRITE, true)
            pcall(vise.native.call, "HUD::SET_BLIP_SCALE", "i32,f32->b", blip, scale)
            buyer_own[point.id] = { blip = blip, style = point.icon.style }
            own += 1
            if said then log(string.format("buyer icon: %s own icon %d restyled (%s)", point.id, blip, tostring(styled))) end
        else
            pins += 1
            if said then log(string.format("buyer icon: %s has no icon of its own to mark", point.id)) end
        end
    end
    if not said then return end
    if best then
        log(string.format("buyer icons: %d marked, %d not, of %d buyers; best %s ($%d)", own, pins, #takers, best.id, best_total))
    else
        log("buyer icons: off")
    end
end

-- TEMPORARY (Num 1): candidate icons for the cooler's map icon, numbered, on the Rusty
-- Anchor's map card, to pick from. Remove once picked.
local ICONS = {
    "STYLE_PERSONAL_VEHICLE_STASH_BAG", "STYLE_AMBIENT_BAG", "AMBIENT_SAFEHOUSE_STASH", "AMBIENT_TREASURE_CHEST",
    "AMBIENT_GROCERY_BAG", "AMBIENT_COLLECTIBLE", "AMBIENT_ACTIVITY_FISHING", "STYLE_ACTIVITY_FISHING",
    "EMOJI_SNOWFLAKE", "AMBIENT_WEAPON_LOCKER", "AMBIENT_SAFE", "BAG_CASH",
    "STYLE_NEW_ITEM", "STYLE_OBJECTIVE", "AMBIENT_WARDROBE", "EMOJI_BEER",
    "STYLE_CASH_TYPE_STASH", "INDEX_PERSONAL", "AMBIENT_INFO", "STYLE_COLLECTIBLE_NEW",
    "AMBIENT_BAR", "BOAT", "STYLE_PARKING_SPOT", "AMBIENT_PICKUP_AMMO",
}
local ICONS_PER_PAGE = 8
local icon_page = 0
local function icon_sheet(): (string, string)
    local parts = { [[<font size="44">]] }
    local first = (icon_page - 1) * ICONS_PER_PAGE
    for i = first + 1, math.min(first + ICONS_PER_PAGE, #ICONS) do
        table.insert(parts, string.format("%d ~BLIP_%s~&#9;", i, ICONS[i]))
        if (i - first) % 4 == 0 then table.insert(parts, "<br>") end
    end
    table.insert(parts, "</font>")
    return string.format("ICONS PAGE %d OF %d", icon_page, math.ceil(#ICONS / ICONS_PER_PAGE)), table.concat(parts)
end

-- TEMPORARY research (Num 3): asks the fish-carry plugin (0.0.10) to list every game native
-- the game's scripts call for the next 8 s (VISE's native tracer), into
-- _research-logs/trace-<n>.txt. Press, then stow the animal in the trunk: comparing a fish
-- with an iguana shows which call makes a carcass item for one and not the other.
local trace_left: number? = nil
local TRACE_ON = true
local trace_n = 0
local function stow_research(dt: number)
    if trace_left then
        trace_left -= dt
        -- a second press stops it at once: the plugin keeps the order of only the last 4096
        -- calls, about ten seconds' worth
        if trace_left <= 0 or select(2, pcall(vise.input.just_pressed, "NUMPAD3")) == true then
            trace_left = nil
            local ok = pcall(vise.events.emit, "reel_leonida.fish_carry.trace", "stop " .. trace_n)
            log(string.format("research: trace %d stop sent %s", trace_n, tostring(ok)))
        end
        return
    end
    if select(2, pcall(vise.input.just_pressed, "NUMPAD3")) ~= true then return end
    -- OFF: on VISE 0.9.8 the game faulted half a second into a recording (2026-12-23, 205
    -- calls written, a write to address 0 at image+0x29E0880). Not started until the
    -- plugin's recorder has been made to run on 0.9.8.
    if not TRACE_ON then
        log("research: the Num 3 recording is switched off (it faulted the game on VISE 0.9.8)")
        return
    end
    trace_n += 1
    trace_left = 8.0   -- the plugin keeps the order of the last 4096 calls: about ten seconds
    local ok = pcall(vise.events.emit, "reel_leonida.fish_carry.trace", "start")
    log(string.format("research: trace %d start sent %s", trace_n, tostring(ok)))
end

-- RESEARCH: a fish out of the cooler (in the hand, on the ground, in a vehicle) gets three
-- carcass items for its species (Fresh, Good, Spoiled) the first time the species is seen, so
-- a fish stowed in a trunk shows in the game's STORAGE list under its own name. The items
-- are copies of the green iguana's three carcass items, which the fish-carry plugin puts in
-- the game's item table at launch, before a save is read; on this event it ties a species'
-- items to its fish: loot table, award pool and the carcass award's lists (see
-- plugins/fish-carry). One species a tick, the first time it is out or in storage.
local CARCASS_LIKE = { 0x194E64E7, 0x81A7F37E, 0x4CF15671 }  -- the iguana leaf table's rows, in order
local CARCASS_MARK = { 0x5EA51DE1, 0x5EA51DE2, 0x5EA51DE3 }
local CARCASS_GRADE = { "Fresh", "Good", "Spoiled" }
local function carcass_items(model: string)
    carcass_done[model] = true
    local sp = Species.by_model[model]
    if not sp then return end
    local words = { "0xF5AFAB9D3DC3D199", sp.id } -- vise-validate: model-hash
    local clean = true
    for q = 1, 3 do
        local item = bit32.bxor(tonumber(string.sub(sp.id, -8), 16) or 0, CARCASS_MARK[q])
        -- Named the way the game names its carcass items: "Adult Green Iguana (Pristine)".
        -- The items themselves are in the game's item table from launch (plugin); the game's
        -- lists read the words from its text table, where the plugin puts them.
        local label = string.gsub(sp.name, "(%a)([%w']*)", function(a: string, b: string) return string.upper(a) .. b end)
            .. " (" .. CARCASS_GRADE[q] .. ")"
        if not pcall(vise.events.emit, "reel_leonida.fish_carry.text", string.format("0x%08X %s", item, label)) then
            clean = false
        end
        table.insert(words, string.format("0x%08X", item))
    end
    local sent = pcall(vise.events.emit, "reel_leonida.fish_carry.carcass", table.concat(words, " "))
    log(string.format("research: carcass items for %s, clean %s, sent %s", sp.name, tostring(clean), tostring(sent)))
end
local function loot_research()
    for _, list in { out, stored } do
        for _, e in list do
            local rec = e.rec or e
            local model = rec and rec.species
            if type(model) == "string" and not carcass_done[model] then
                carcass_items(model)
                return
            end
        end
    end
end

-- TEMPORARY research: logs Jason's criminal profile score whenever it changes, with the
-- change, so that a throw that costs something shows up whatever the game's route for it
-- is (no event native was called for three throws on an empty beach, 2026-12-21). Reads
-- only: PLAYER::_GET_STORY_CHARACTER_TEMPERAMENT_VALUE, once a second.
local profile_wait, profile_was = 0.0, nil :: number?
local function profile_research(dt: number)
    profile_wait -= dt
    if profile_wait > 0 then return end
    profile_wait = 1.0
    local ok, v = pcall(vise.native.call, "PLAYER::_GET_STORY_CHARACTER_TEMPERAMENT_VALUE", "i32->f32", 0x257E5BAC)
    if not ok or type(v) ~= "number" then return end
    if profile_was == nil then
        log(string.format("research: profile score %.3f", v))
    elseif math.abs(v - profile_was) > 0.0005 then
        log(string.format("research: profile score %.3f -> %.3f (%+.3f)", profile_was, v, v - profile_was))
    end
    profile_was = v
end

local function card_tick(dt: number)
    stow_research(dt)
    profile_research(dt)
    loot_research()
    if select(2, pcall(vise.input.just_pressed, "NUMPAD1")) == true then
        icon_page = (icon_page + 1) % (math.ceil(#ICONS / ICONS_PER_PAGE) + 1)
        card_wait = 0
        log("icon sheet page " .. icon_page)
    end
    if not loaded then return end
    card_wait -= dt
    if card_wait > 0 then return end
    card_wait = 1.0
    -- The card and the best-buyer icon count what SELL FISH sells: the fish in a cooler that is
    -- with the player. A fish in the hand, on the ground or in a trunk is not quoted.
    local fish = if cooler_with_you() then cooler:list() else {}
    local catch = Cooler.new(#fish, fish)
    best_buyer_icon(catch)
    for _, point in SellPoints.list do
        local card = point.card
        if not card then continue end
        local spoiled = false
        for _, f in fish do
            if not Sell.takes(point, f) then spoiled = true end
        end
        local title, desc = BuyerCard.build({
            name = point.name, sentence = card.sentence, spoiled = spoiled,
            salt = { level = market:demand(point.id, "salt", day), amount = Sell.quote(catch, market, point, day, "salt").total },
            fresh = { level = market:demand(point.id, "fresh", day), amount = Sell.quote(catch, market, point, day, "fresh").total },
        })
        if icon_page > 0 and point.id == "rusty_anchor" then title, desc = icon_sheet() end
        if card_shown[point.id] == title .. desc then continue end
        -- A card that was already looked at kept its old words when new ones were written
        -- over them (Anakala Sam's, 2026-12-20). So the old words are taken away first and
        -- the new ones written on the next pass.
        if card_shown[point.id] ~= nil and card_shown[point.id] ~= "" then
            Ui.label_clear(card.desc)
            for _, key in card.names do Ui.label_clear(key) end
            card_shown[point.id] = ""
            continue
        end
        local ok = Ui.label_set(card.desc, desc)
        for _, key in card.names do ok = Ui.label_set(key, title) and ok end
        card_shown[point.id] = title .. desc
        log(string.format("map card %s: %s (%d + %d bytes)", point.id, if ok then "set" else "REFUSED", #title, #desc))
    end
end

local function card_clear()
    for _, point in SellPoints.list do
        local card = point.card
        if card and card_shown[point.id] then
            Ui.label_clear(card.desc)
            for _, key in card.names do Ui.label_clear(key) end
        end
    end
    card_shown = {}
    buyer_icons_off()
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
        spoil_tick(clock)
    end
    rod_out = Fishing.rod_out(p)
    local fish, model = Fishing.carried_ped(p)
    -- The kept fish in the hand is a carried ped too, and it is not a catch: KEEP on it
    -- (the button is also sprint) swapped the fish out from under the carry (2026-12-19).
    if fish and FishHand.is_ours(fish) then fish, model = nil, nil end
    if fish and model and from_storage(fish, model) then fish, model = nil, nil end
    local x, y, z = World.player_pos(p)
    flow:poll(dt, {
        fish = fish, model = model, lure = if fish then Fishing.lure_model(p) else nil,
        x = x or 0, y = y or 0, z = z or 0,
        day = day, hour = hour, unix = vise.time.now(),
        in_mission = in_mission,
    })
end

FishTap.start()

-- Nothing is asked of the world while the game is loading: on a launch (2026-12-20) the mod ran
-- behind the loading screen, the cooler fell through unloaded ground and the closest-vehicle
-- call faulted inside the game. The screen must have been faded in for a second.
local world_ready_for = 0.0
local world_ready_said = false
local function world_ready(dt: number): boolean
    local ok, faded_in = pcall(vise.native.call, "CAMERA::IS_SCREEN_FADED_IN", "->b")
    if ok and faded_in ~= true then
        world_ready_for = 0
        if world_ready_said then
            world_ready_said = false
            log("waiting: the screen is faded out")
        end
        return false
    end
    world_ready_for += dt
    if world_ready_for < 1.0 then return false end
    if not world_ready_said then
        world_ready_said = true
        log("the world is up: running")
    end
    return true
end

vise.on_tick(function(dt: number)
    if not world_ready(dt) then return end
    running_for += dt
    Ui.tick()
    local state = store:poll()
    if state then take_state(state) end
    -- A New Game from the pause menu: the open playthrough's cooler and records must not
    -- follow into the new story (VISE 0.9.7, vise.gameui.save_reset).
    if loaded and NewStory.tick(dt, (store :: any).gen) then
        local holds = cooler:count() > 0 or cooler_at ~= nil or next(tally) ~= nil
        local can = type((vise.gameui :: any).save_reset) == "function"
        log(string.format("a new story was started with this one's data open (cooler %d, holds data %s, reset available %s, armed %s)",
            cooler:count(), tostring(holds), tostring(can), tostring(NewStory.ARMED)))
        if holds and can and NewStory.ARMED then
            local gen, why = Guard.try("gameui.save_reset", (vise.gameui :: any).save_reset)
            log("save data of the old story dropped: " .. tostring(gen) .. " " .. tostring(why or ""))
        end
    end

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
    card_tick(dt)
end)

vise.on_unload(function()
    log("unloading")
    Ui.close_all()
    FishSway.stop()
    if idles_off and ped then World.idle_motions(ped, true) end
    card_clear()
    -- the fish in the hand is not in the save: back into the cooler when there is room
    buyers:cleanup()
    CoolerStore.cancel()
    CoolerTake.cancel()
    -- a fish lying in a vehicle stays there: it is in the save and is found again on load
    pcall(save)
    for i = #out, 1, -1 do
        local e = out[i]
        if e.veh and e.h:state() == "ground" then
            e.h:release()
        elseif not select(2, pcall(store_fish, e, "reload")) then
            e.h:remove()
        end
    end
    CoolerProp.remove()
end)

log("Reel Leonida " .. VERSION .. " loaded")
