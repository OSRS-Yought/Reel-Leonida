-- reel_leonida_probe.luau: Round 1 research script for Reel Leonida 0.1. NOT part of the mod.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- Seven things 0.1 depends on have never been tried in the game. Each one is tried here
-- behind its own key (docs/plans/2026-12-19-keep-and-sell-0.1-plan.md, Task 1). Nothing
-- happens until a key is pressed, except P2, which shows a KEEP prompt while a caught
-- fish is held. Every result is one line in vise.log starting with [reel-probe], and a
-- short hint on screen so you can see the key was read.
--
-- Keys are on the number pad (Num Lock on), because VODKA, VISE and overlays already use
-- most F keys on Yought's PC (F5 on-foot mode, F6 cursor lock, F7 first person, ...).
-- The number matches the probe number:
--   Num 1  P1  delete the fish you are holding (only a fish this session's catches or
--              the species list recognise)
--   auto   P2  KEEP prompt on a held fish; a second kind of KEEP prompt 3 seconds later
--   Num 3  P3  read the wallet, add $1, read it again
--   Num 4  P4  read and write a small counter kept in your story saves
--   Num 5  P5  two map blips where you stand: one named, one plain
--   Num 6  P6  open a pause-style page; add a "Reel Leonida" row to the pause menu
--   Num 7  P7  mission flag and the in-game clock and date
--
-- BACK UP YOUR SAVE FIRST: Num 1 deletes a fish, Num 3 adds $1, Num 4 writes into story saves.
-- Temporary: this file is deleted before the 0.1 release.

local Game = require("reel_leonida/game/fishing")
local FishTap = require("reel_leonida/catch/fish_tap")
local Species = require("reel_leonida/data/species")
local Prompt = require("prompt_helpers")
local GameUI = require("game_ui")
local UI = require("ui_kit")

local WALLET = 0x96F2DE61 -- PATHSET_PLAYER_CURRENCY (VISE docs/luau-cookbook.md, Money)
local SAVE_NAME = "Reel Leonida Probe"
local POLL_EVERY = 0.1
local SECOND_PROMPT_AFTER = 3.0 -- seconds a fish is held before the second prompt kind
local DELETE_STEP = 0.5         -- seconds between delete attempts
local WATCH_FOR = 6             -- seconds of once-a-second lines after a delete

local function log(s: string) vise.log("[reel-probe] " .. s) end

local function hint(body: string)
    pcall(GameUI.hint, "REEL LEONIDA PROBE", body, 5)
end

-- A game call that can never raise into the tick. Returns ok, then the results.
local function native(name: string, sig: string, ...: any): (boolean, any, any, any)
    local ok, a, b, c = pcall(vise.native.call, name, sig, ...)
    if not ok then log("call failed: " .. name .. " (" .. tostring(a) .. ")") end
    return ok, a, b, c
end

local function exists(h: string): boolean
    local ok, yes = pcall(vise.native.call, "ENTITY::DOES_ENTITY_EXIST", "h->b", h)
    return ok and yes == true
end

-- DELETE_ENTITY and DELETE_PED take a pointer to the handle, so it goes in as 16 bytes.
local function handle_buffer(h: string): buffer
    return buffer.fromstring(h)
end

-- ---------------------------------------------------------------------------------------
-- Which carried thing is a fish. The game lets you carry other things too (seen in
-- testing), so a fish is: a carried ped that fish-tap reported as a catch this session,
-- or whose model is in the species list.
-- ---------------------------------------------------------------------------------------

local caught: { [string]: boolean } = {}

FishTap.start()
FishTap.listen(function(kind, data)
    if kind == "catch" and data.handle then
        caught[data.handle] = true
        log(string.format("catch seen from fish-tap: weight_lb=%s", tostring(data.weight_lb)))
    end
end)

local function is_fish(handle: string, model: string?): (boolean, string)
    if caught[handle] then return true, "fish-tap catch" end
    local species = model and Species.by_id[model]
    if species then return true, "known species " .. species.name end
    return false, "not a catch from this session and not a known species"
end

-- ---------------------------------------------------------------------------------------
-- State
-- ---------------------------------------------------------------------------------------

local wait = 0.0
local rod_out = false
local held: string? = nil
local held_model: string? = nil
local held_is_fish = false
local held_for = 0.0

local prompt_a: number? = nil       -- P2, prompt_helpers on the fish
local prompt_b: number? = nil       -- P2, vise.gameui.prompt
local prompt_b_tried = false

type DeleteJob = { fish: string, step: number, wait: number, watch: number, watch_wait: number }
local job: DeleteJob? = nil

local blips: { number } = {}
local page: any = nil
local pause_row: number? = nil
local save_presses = 0

-- ---------------------------------------------------------------------------------------
-- P2: KEEP prompt while holding
-- ---------------------------------------------------------------------------------------

local function p2_clear()
    if prompt_a then
        local ok, why = Prompt.remove(prompt_a)
        log("P2 prompt A removed: " .. tostring(ok) .. (if why then " (" .. why .. ")" else ""))
        prompt_a = nil
    end
    if prompt_b then
        local ok, hid, why = pcall(vise.gameui.prompt_hide, prompt_b)
        log("P2 prompt B hidden: " .. tostring(ok and hid) .. (if why then " (" .. tostring(why) .. ")" else ""))
        prompt_b = nil
    end
    prompt_b_tried = false
end

local function p2_start(fish: string)
    local ok, id, why = pcall(Prompt.on, fish, "KEEP")
    if ok and type(id) == "number" then
        prompt_a = id
        log("P2 prompt A (prompt_helpers on the fish) made, id " .. tostring(id))
    else
        log("P2 prompt A NOT made: " .. tostring(if ok then why else id))
    end
end

local function p2_second()
    prompt_b_tried = true
    local ok, id, why = pcall(vise.gameui.prompt, "KEEP")
    if ok and type(id) == "number" then
        prompt_b = id
        log("P2 prompt B (vise.gameui.prompt) made, id " .. tostring(id))
    else
        log("P2 prompt B NOT made: " .. tostring(if ok then why else id))
    end
end

-- Raw state once a second while a prompt is up, and every Shift or pad A press, so a press the
-- game does not report can be told apart from a prompt that is not really there.
local p2_state_wait = 0.0
local function p2_raw(id: number?): string
    if not id then return "none" end
    local ok, done = pcall(vise.native.call, "PLAYER::_GET_HAS_INTERACTION_BEEN_COMPLETED", "i32->b", id)
    return (if ok then tostring(done) else "ERR") .. "/exists=" .. tostring(Prompt.exists(id))
end
local function p2_state(dt: number)
    if not prompt_a and not prompt_b then return end
    local key = vise.input.just_pressed("SHIFT")
    local ok_pad, pad = pcall(vise.input.pad_just_pressed, "A")
    local shift = key or (ok_pad and pad == true)
    p2_state_wait -= dt
    if not shift and p2_state_wait > 0 then return end
    p2_state_wait = 1.0
    local ok_b, b_pressed, b_why = false, nil, nil
    if prompt_b then ok_b, b_pressed, b_why = pcall(vise.gameui.prompt_pressed, prompt_b) end
    log(string.format("P2 state%s: A completed=%s  B raw=%s gameui_pressed=%s %s",
        if shift then (if key then " (SHIFT just pressed)" else " (pad A just pressed)") else "", p2_raw(prompt_a), p2_raw(prompt_b),
        tostring(if ok_b then b_pressed else "n/a"), tostring(b_why or "")))
end

-- Every change of the raw "completed" value, tick by tick.
local raw_a: string? = nil
local raw_b: string? = nil
local function p2_edges()
    local a = if prompt_a then p2_raw(prompt_a) else nil
    local b = if prompt_b then p2_raw(prompt_b) else nil
    if a ~= raw_a then log("P2 raw A: " .. tostring(raw_a) .. " -> " .. tostring(a)) end
    if b ~= raw_b then log("P2 raw B: " .. tostring(raw_b) .. " -> " .. tostring(b)) end
    raw_a, raw_b = a, b
end

local p1_start: () -> ()

-- Round 1 finding: the KEEP prompt draws inside the game's catch card with the right
-- button (pad A, Shift on keyboard), but the game never reports it as pressed while the
-- card is up. So the button it shows is read directly, and counts as KEEP.
local function p2_direct()
    if not prompt_a or not held or not held_is_fish or job then return end
    local key = vise.input.just_pressed("SHIFT")
    local ok_pad, pad = pcall(vise.input.pad_just_pressed, "A")
    if not key and not (ok_pad and pad == true) then return end
    log("P2 KEEP read directly from " .. (if key then "Shift" else "pad A") .. "; removing the fish as a keep would")
    p1_start()
end

local function p2_presses()
    p2_direct()
    if prompt_a and Prompt.pressed(prompt_a) then
        log("P2 prompt A PRESSED")
        hint("KEEP pressed (prompt A). Probe only: nothing was kept.")
    end
    if prompt_b then
        local ok, pressed = pcall(vise.gameui.prompt_pressed, prompt_b)
        if ok and pressed == true then
            log("P2 prompt B PRESSED")
            hint("KEEP pressed (prompt B). Probe only: nothing was kept.")
        end
    end
end

-- ---------------------------------------------------------------------------------------
-- P1: remove a held fish
-- ---------------------------------------------------------------------------------------

function p1_start()
    if job then
        hint("P1 is still running. Wait a few seconds.")
        return
    end
    if not held then
        log("P1 skipped: you are not carrying anything")
        hint("P1: hold a caught fish first, then press Num 1.")
        return
    end
    local yes, why = is_fish(held, held_model)
    if not yes then
        log("P1 refused: carried model " .. tostring(held_model) .. " is " .. why)
        hint("P1 refused: this is not a fish the probe recognises.")
        return
    end
    log("P1 start: deleting carried fish model=" .. tostring(held_model) .. " (" .. why .. ")")
    p2_clear()
    job = { fish = held, step = 0, wait = 0, watch = 0, watch_wait = 0 }
    hint("KEEP: the fish is being removed (probe, nothing is stored). Now try to walk, then cast again.")
end

local STEPS = { "ENTITY::DELETE_ENTITY", "PED::DELETE_PED", "mission entity + ENTITY::DELETE_ENTITY" }

local function p1_tick(dt: number, ped: string?)
    local j = job
    if not j then return end
    if j.step <= #STEPS then
        j.wait -= dt
        if j.wait > 0 then return end
        j.wait = DELETE_STEP
        if j.step > 0 then
            local gone = not exists(j.fish)
            log(string.format("P1 after step %d (%s): fish %s", j.step, STEPS[j.step],
                if gone then "GONE" else "still exists"))
            if gone then
                log("P1 RESULT: removed by step " .. tostring(j.step) .. " (" .. STEPS[j.step] .. ")")
                j.step = #STEPS + 1
                return
            end
            if j.step == #STEPS then
                log("P1 RESULT: fish NOT removed by any step")
                j.step = #STEPS + 1
                return
            end
        end
        j.step += 1
        if j.step == 1 then
            native("ENTITY::DELETE_ENTITY", "buf->", handle_buffer(j.fish))
        elseif j.step == 2 then
            native("PED::DELETE_PED", "buf->", handle_buffer(j.fish))
        else
            native("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", j.fish, true, true)
            native("ENTITY::DELETE_ENTITY", "buf->", handle_buffer(j.fish))
        end
        return
    end
    -- Once a second for a few seconds: is the player still in the hold pose?
    j.watch_wait -= dt
    if j.watch_wait > 0 then return end
    j.watch_wait = 1.0
    j.watch += 1
    local carrying = false
    if ped then
        local ok, c = pcall(vise.native.call, "PED::_GET_FIRST_ENTITY_PED_IS_CARRYING", "h->h", ped)
        carrying = ok and c ~= nil and vise.native.handle_valid(c)
    end
    log(string.format("P1 watch %d/%d: fish_exists=%s still_carrying=%s rod_out=%s", j.watch, WATCH_FOR,
        tostring(exists(j.fish)), tostring(carrying), tostring(if ped then Game.rod_out(ped) else nil)))
    if j.watch >= WATCH_FOR then
        log("P1 done. Could you walk and cast again? Tell Claude.")
        job = nil
    end
end

-- ---------------------------------------------------------------------------------------
-- P3 to P7: one key each
-- ---------------------------------------------------------------------------------------

local function p3_wallet()
    local ok_r, entry = pcall(vise.native.resolve, "VISE::_ADD_CASH")
    log("P3 resolve VISE::_ADD_CASH: " .. tostring(ok_r) .. " " .. tostring(entry))
    if not ok_r or not entry then
        log("P3 RESULT: no _ADD_CASH on this build")
        hint("P3: the wallet call is not available.")
        return
    end
    local ok1, before = native("VISE::_ADD_CASH", "u32,i64->i64", WALLET, 0)
    if not ok1 or type(before) ~= "number" or before < 0 then
        log("P3 RESULT: wallet read failed, got " .. tostring(before))
        hint("P3: the wallet could not be read.")
        return
    end
    local ok2, after_add = native("VISE::_ADD_CASH", "u32,i64->i64", WALLET, 1)
    local ok3, after = native("VISE::_ADD_CASH", "u32,i64->i64", WALLET, 0)
    log(string.format("P3 RESULT: before=%s add_returned=%s (%s) after=%s (%s)", tostring(before),
        tostring(after_add), tostring(ok2), tostring(after), tostring(ok3)))
    hint(string.format("P3: wallet $%s, then $%s after adding $1. Does the HUD agree?", tostring(before),
        tostring(after)))
end

local function p4_save()
    save_presses += 1
    local ok, gen, payload, why = pcall(vise.gameui.save_get, SAVE_NAME)
    if not ok or type(gen) ~= "number" then
        log("P4 RESULT: save_get unavailable: " .. tostring(if ok then payload else gen))
        hint("P4: story-save data is not available.")
        return
    end
    log(string.format("P4 save_get: generation=%d payload=%s note=%s", gen, tostring(payload), tostring(why)))
    local count = (tonumber(payload) or 0) + 1
    local ok_s, set, set_why = pcall(vise.gameui.save_set, SAVE_NAME, gen, tostring(count))
    log(string.format("P4 RESULT: save_set(%d) -> %s %s (press %d this session)", count, tostring(ok_s and set),
        tostring(if ok_s then set_why else set), save_presses))
    hint(string.format("P4: save counter was %s, now %d. Wrote: %s.", tostring(payload), count,
        tostring(ok_s and set)))
end

local function p5_blips(ped: string?)
    if not ped then
        log("P5 skipped: no player ped")
        return
    end
    local ok, x, y, z = native("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    if not ok or type(x) ~= "number" then
        log("P5 RESULT: could not read the player's position")
        return
    end
    log(string.format("P5 at %.1f, %.1f, %.1f", x, y, z))
    local ok_a, id_a, why_a = pcall(GameUI.map.blip, { x, y, z }, { text = "Fish Stand (probe)" })
    log("P5 named blip: " .. tostring(if ok_a then id_a else nil) .. " " .. tostring(if ok_a then why_a else id_a))
    if ok_a and type(id_a) == "number" then table.insert(blips, id_a) end
    local ok_b, id_b, why_b = pcall(GameUI.map.blip, { x + 15, y, z })
    log("P5 plain blip (15 m east): " .. tostring(if ok_b then id_b else nil) .. " "
        .. tostring(if ok_b then why_b else id_b))
    if ok_b and type(id_b) == "number" then table.insert(blips, id_b) end
    hint("P5: open the map. Is there a blip named Fish Stand (probe), and a plain one beside it?")
end

local function p6_screens()
    if pause_row == nil then
        local ok, id, why = pcall(vise.gameui.pause.row_add, "Reel Leonida")
        if ok and type(id) == "number" then
            pause_row = id
            log("P6 pause row added, id " .. tostring(id) .. ". Open the pause menu and select it.")
        else
            log("P6 pause row NOT added: " .. tostring(if ok then why else id))
        end
    end
    local ok, err = pcall(function()
        if page == nil then
            page = UI.pause({
                title = "Reel Leonida (probe)",
                rows = {
                    UI.info("Cooler", "3 of 12 fish"),
                    UI.info("Snook", "6 lb 4 oz"),
                    UI.info("Atlantic tarpon", "41 lb 0 oz"),
                },
                on_open = function() log("P6 page opened") end,
                on_close = function() log("P6 page closed") end,
            })
        end
        page:open()
    end)
    log("P6 RESULT: ui_kit page open call " .. (if ok then "ran" else "FAILED: " .. tostring(err))
        .. "; pause row id " .. tostring(pause_row))
    hint("P6: a page should be open now. Close it, then look for Reel Leonida in the pause menu.")
end

local function clock_value(ok: boolean, v: any): string
    return if ok then tostring(v) else "ERR(" .. tostring(v) .. ")"
end

local function p7_mission()
    local ok_m, active, why = pcall(vise.story.is_mission_active)
    local ok_f, flag, flag_why = pcall(vise.gameui.mission_flag)
    log(string.format("P7 RESULT: is_mission_active=%s (%s) mission_flag=%s (%s)",
        tostring(if ok_m then active else "ERR"), tostring(if ok_m then why else active),
        tostring(if ok_f then flag else "ERR"), tostring(if ok_f then flag_why else flag)))
    local hour = clock_value(pcall(vise.native.call, "CLOCK::GET_CLOCK_HOURS", "->i32"))
    local minute = clock_value(pcall(vise.native.call, "CLOCK::GET_CLOCK_MINUTES", "->i32"))
    local day = clock_value(pcall(vise.native.call, "CLOCK::GET_CLOCK_DAY_OF_MONTH", "->i32"))
    local month = clock_value(pcall(vise.native.call, "CLOCK::GET_CLOCK_MONTH", "->i32"))
    local year = clock_value(pcall(vise.native.call, "CLOCK::GET_CLOCK_YEAR", "->i32"))
    local weekday = clock_value(pcall(vise.native.call, "CLOCK::GET_CLOCK_DAY_OF_WEEK", "->i32"))
    log(string.format("P7 RESULT: clock hour=%s minute=%s day_of_month=%s month=%s year=%s day_of_week=%s",
        hour, minute, day, month, year, weekday))
    hint(string.format("P7: mission active = %s. Clock %s:%s, day %s, month %s, year %s.",
        tostring(if ok_m then active else "error"), hour, minute, day, month, year))
end

-- ---------------------------------------------------------------------------------------
-- Tick
-- ---------------------------------------------------------------------------------------

local announced = false

local function poll(ped: string)
    local now_out = Game.rod_out(ped)
    if now_out ~= rod_out then
        rod_out = now_out
        log("rod " .. (if rod_out then "out" else "away"))
    end

    local fish, model = Game.carried_ped(ped)
    if fish ~= held then
        if held then p2_clear() end
        held, held_model, held_for, held_is_fish = fish, model, 0.0, false
        if fish then
            local yes, why = is_fish(fish, model)
            held_is_fish = yes
            log("carrying model=" .. tostring(model) .. ": " .. (if yes then "a fish (" else "NOT a fish (") .. why .. ")")
            if yes and not job then p2_start(fish) end
        end
    elseif fish then
        held_for += POLL_EVERY
        -- fish-tap's catch can arrive a moment after the fish is in hand
        if not held_is_fish and held_for <= 2.0 and is_fish(fish, model) then
            held_is_fish = true
            log("carried thing is a fish after all (fish-tap catch arrived)")
            if not job then p2_start(fish) end
        end
        if held_is_fish and not job and not prompt_b_tried and held_for >= SECOND_PROMPT_AFTER then
            p2_second()
        end
    end
end

vise.on_tick(function(dt: number)
    if not vise.native.available() then return end
    if not announced then
        announced = true
        log("probe loaded. Number pad keys: 1 delete held fish, 3 wallet, 4 save, 5 blips, 6 screens, 7 mission and clock")
    end

    FishTap.update(dt, rod_out or held_is_fish)
    pcall(UI.tick, dt)

    local ped = Game.player_ped()

    -- Presses are read before the carry check, every tick, so a press that also ends the
    -- carry (the card closing) is not lost when the prompts are cleared.
    p2_edges()
    p2_state(dt)
    p2_presses()

    wait -= dt
    if wait <= 0 and ped then
        wait = POLL_EVERY
        poll(ped)
    end

    p1_tick(dt, ped)

    if vise.input.just_pressed("NUMPAD1") then p1_start() end
    if vise.input.just_pressed("NUMPAD3") then p3_wallet() end
    if vise.input.just_pressed("NUMPAD4") then p4_save() end
    if vise.input.just_pressed("NUMPAD5") then p5_blips(ped) end
    if vise.input.just_pressed("NUMPAD6") then p6_screens() end
    if vise.input.just_pressed("NUMPAD7") then p7_mission() end
end)

-- Take our prompts, blips and pause row away when the script is unloaded or reloaded.
vise.on_unload(function()
    pcall(Prompt.remove_all)
    if prompt_b then pcall(vise.gameui.prompt_hide, prompt_b) end
    for _, id in blips do pcall(GameUI.map.remove_blip, id) end
    if pause_row then pcall(vise.gameui.pause.row_remove, pause_row) end
    if page then pcall(function() page:close() end) end
end)
