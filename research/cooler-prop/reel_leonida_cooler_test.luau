-- reel_leonida_cooler_test.luau: research test, NOT part of the mod.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- Yought's idea (2026-12-18): the cooler is a real object. You carry it, set it down, and
-- press a button on it to see your fish in the game's own list menu (the fridge menu).
-- This test tries the parts that have never been run:
--   1. can the game's own fish-cooler prop be put in the world next to the player;
--   2. does a prompt on it show, and is its press read;
--   3. does the list menu open from it.
--   4. can it be carried: pinned beside the player's right hand, then set down again.
-- First run (2026-12-18): 1 to 3 all work. The prompt shows on Y, its press is read, and
-- the list opens. The cooler hung about 0.4 m in the air, so it is now asked for lower.
--
-- On the cooler: tap Y to look inside, hold Y to carry it (the list's PICK UP COOLER row
-- does the same, for the keyboard). While carrying, the prompt reads SET DOWN.
--   Num 8   set the cooler down in front of you / pick it up / set it down again
--   Num 9   try the next cooler model (three to compare)
-- Every step is one [reel-cooler] line in vise.log, plus a hint on screen.
-- The list shows made-up fish. Nothing is kept, sold or saved.

local Prompt = require("prompt_helpers")
local GameUI = require("game_ui")
local ListMenu = require("list_menu_helpers")

local MODELS = {
    "prop_am_con_bag_player_fish_cooler_01a",
    "prop_am_ice_cooler_01a",
    "prop_am_icebox_01a",
}
-- Prompt kinds ("definitions") the game itself was seen using for its own prompts
-- (recorded 2026-12-18 with the interact-tap recorder). The first is VISE's plain press.
-- Num 9 walks through them to find the one that draws the hold ring.
local STYLES = { 0x86466347, 0x05FA5BA2, 0x044558E2, 0xB7381440, 0x53B32943, 0x3FD59E76, 0xCA2A4B00,
    0x2FAE7160, 0xD9EAA05D, 0xD3C3444B, 0xC11A5A52, 0x9C5F276E, 0x98E6E599, 0x7FBDC842, 0x780D2149 }
local style_i = 1
local AHEAD = 1.0        -- metres in front of the player
local FIND_FOR = 10.0    -- seconds to look for the object after asking for it
local MOCK = { "Atlantic Spanish mackerel  1 lb 4 oz", "Yellowtail snapper  2 lb 1 oz", "Permit  16 lb 1 oz",
    "Pick up cooler", "Close" }
local PICK_UP_ROW = 4
-- The player's position is about a metre above the ground they stand on.
local FEET = 1.0
-- Where the carried cooler sits, in the player's own frame: metres right, forward, up.
local CARRY = { 0.33, 0.05, -0.62 }
local ATTACH_SIG = "h,h,i32,v3,v3,b,b,b,b,i32->"   -- as VISE's body_prop pins a prop

local function log(s: string) vise.log("[reel-cooler] " .. s) end
local function hint(body: string) pcall(GameUI.hint, "REEL LEONIDA TEST", body, 5) end

local function native(name: string, sig: string, ...: any): (boolean, any, any, any)
    local ok, a, b, c = pcall(vise.native.call, name, sig, ...)
    if not ok then log("call failed: " .. name .. " (" .. tostring(a) .. ")") end
    return ok, a, b, c
end

local function valid(h: any): boolean
    return type(h) == "string" and vise.native.handle_valid(h)
end

local model_i = 1
local cooler: string? = nil
local prompt: number? = nil
local asked_at: { number }? = nil   -- where the object was asked for
local asking_for = 0.0
local find_wait = 0.0
local raw_done: string? = nil
local announced = false
local carrying = false

local function model_key(): string
    return vise.mm3_64(MODELS[model_i])
end

local function remove_cooler(why: string)
    if prompt then
        pcall(Prompt.remove, prompt)
        prompt = nil
    end
    if ListMenu.is_open() then ListMenu.close() end
    if cooler then
        native("ENTITY::DELETE_ENTITY", "buf->", buffer.fromstring(cooler))
        log("cooler removed (" .. why .. ")")
        cooler = nil
    end
    asked_at, raw_done, carrying = nil, nil, false
end

local function place()
    local ok_p, ped = native("PLAYER::PLAYER_PED_ID", "->h")
    if not ok_p or not valid(ped) then return end
    local ok_c, x, y, z = native("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    local ok_f, fx, fy = native("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", ped)
    if not ok_c or type(x) ~= "number" then return end
    if not ok_f or type(fx) ~= "number" then fx, fy = 0, 1 end
    local name = MODELS[model_i]
    local ok_v, is_valid = native("STREAMING::IS_MODEL_VALID", "u64->b", model_key())
    log(string.format("model %s key=%s valid=%s", name, tostring(model_key()), tostring(ok_v and is_valid)))
    local px, py, pz = x + fx * AHEAD, y + fy * AHEAD, z - FEET
    local ok, queued = native("VISE::_CREATE_OBJECT", "u64,v3,b->i32", model_key(), px, py, pz, true)
    log(string.format("asked for %s at %.2f, %.2f, %.2f: ok=%s queued=%s", name, px, py, pz, tostring(ok), tostring(queued)))
    if ok and queued == 1 then
        asked_at, asking_for, find_wait = { px, py, pz }, 0.0, 0.0
        hint("Setting the cooler down (" .. name .. ").")
    else
        hint("The game did not take the cooler request. See the log.")
    end
end

local function make_prompt()
    local h = cooler
    if not h then return end
    if prompt then pcall(Prompt.remove, prompt); prompt = nil end
    Prompt.DEFINITION = STYLES[style_i]
    local ok_pr, id, why = pcall(Prompt.on, h, "OPEN COOLER")
    Prompt.DEFINITION = STYLES[1]
    if ok_pr and type(id) == "number" then
        prompt = id
        log(string.format("prompt made on the cooler, id %s, style %d (0x%08X)", tostring(id), style_i, STYLES[style_i]))
    else
        log(string.format("prompt NOT made with style %d (0x%08X): %s", style_i, STYLES[style_i],
            tostring(if ok_pr then why else id)))
    end
end

local function look_for(dt: number)
    local at = asked_at
    if not at or cooler then return end
    asking_for += dt
    find_wait -= dt
    if find_wait > 0 then return end
    find_wait = 0.25
    for _, mission in { true, false } do
        local ok, h = pcall(vise.native.call, "OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h",
            at[1], at[2], at[3], 3.0, model_key(), 0, mission)
        if ok and valid(h) then
            cooler = h
            local _, cx, cy, cz = native("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
            log(string.format("cooler FOUND after %.1fs (mission=%s) at %s, %s, %s", asking_for, tostring(mission),
                tostring(cx), tostring(cy), tostring(cz)))
            make_prompt()
            hint("Cooler is down. Tap Y to look inside, hold Y to carry it.")
            return
        end
    end
    if asking_for >= FIND_FOR then
        log("cooler NOT found within " .. tostring(FIND_FOR) .. "s of asking")
        hint("No cooler appeared. See the log.")
        asked_at = nil
    end
end

-- Pins the cooler beside the player's right hand. No carry animation yet.
local function pick_up()
    local h = cooler
    if not h or carrying then return end
    local ok_p, ped = native("PLAYER::PLAYER_PED_ID", "->h")
    if not ok_p or not valid(ped) then return end
    if ListMenu.is_open() then ListMenu.close() end
    native("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", h, false, false, false)
    local ok = native("ENTITY::ATTACH_ENTITY_TO_ENTITY", ATTACH_SIG, h, ped, -1,
        CARRY[1], CARRY[2], CARRY[3], 0, 0, 0, false, false, false, false, 2)
    carrying = ok
    log("pick up: attach call ok=" .. tostring(ok))
    if ok and prompt then
        local set, why = Prompt.set_text(prompt, "SET DOWN")
        log("prompt text SET DOWN: " .. tostring(set) .. " " .. tostring(why or ""))
    end
    hint(if ok then "Carrying the cooler. Walk around. Press Y on SET DOWN, or Num 8, to set it down."
        else "Could not pick the cooler up. See the log.")
end

local function set_down()
    remove_cooler("set down: the carried one is replaced by a new one on the ground")
    place()
end

local function open_list()
    local rows: { ListMenu.Row } = {}
    for i, text in MOCK do rows[i] = { text = text, enabled = true } end
    local ok, why = ListMenu.open(rows, { stay_open = true })
    log(if ok then "cooler list open" else "no cooler list: " .. tostring(why))
end

local HOLD_TO_CARRY = 0.70   -- seconds Y is held before it counts as "carry"
local y_held: number? = nil  -- seconds since the prompt press while Y stays down
local carried_for = 0.0

-- Ways to fill the prompt's ring while Y is held (Num 9 walks through them). The game has
-- two calls a script can use for this; what their extra arguments mean is not known yet.
local RINGS = { "no ring", "progress", "radial A", "radial B", "radial C" }
local ring_i = 2
local ring_err: { [number]: boolean } = {}

local function ring(id: number, frac: number)
    local ok, why = true, nil :: any
    if ring_i == 2 then
        ok, why = pcall(vise.native.call, "PLAYER::_SET_PLAYER_ACTION_PROMPT_PROGRESS", "i32,f32->", id, frac)
    elseif ring_i == 3 then
        ok, why = pcall(vise.native.call, "PLAYER::_SET_PLAYER_ACTION_PROMPT_RADIAL_PROGRESS", "i32,b,f32,b,f32->",
            id, true, frac, false, 0.0)
    elseif ring_i == 4 then
        ok, why = pcall(vise.native.call, "PLAYER::_SET_PLAYER_ACTION_PROMPT_RADIAL_PROGRESS", "i32,b,f32,b,f32->",
            id, true, frac, true, frac)
    elseif ring_i == 5 then
        ok, why = pcall(vise.native.call, "PLAYER::_SET_PLAYER_ACTION_PROMPT_RADIAL_PROGRESS", "i32,b,f32,b,f32->",
            id, false, 0.0, true, frac)
    end
    if not ok and not ring_err[ring_i] then
        ring_err[ring_i] = true
        log("ring call FAILED (" .. RINGS[ring_i] .. "): " .. tostring(why))
    end
end

local function prompt_tick(dt: number)
    local id = prompt
    if not id then
        y_held = nil
        return
    end
    carried_for = if carrying then carried_for + dt else 0.0
    if y_held ~= nil then
        local ok_y, down = pcall(vise.input.pad_is_down, "Y")
        if ok_y and down == true then
            y_held += dt
            ring(id, math.min(y_held / HOLD_TO_CARRY, 1.0))
            if y_held >= HOLD_TO_CARRY then
                log(string.format("Y HELD %.2fs: carry (ring: %s)", y_held, RINGS[ring_i]))
                ring(id, 0.0)
                y_held = nil
                pick_up()
                return
            end
        else
            log(string.format("Y TAPPED (%.2fs): look inside", y_held))
            ring(id, 0.0)
            y_held = nil
            if not carrying and not ListMenu.is_open() then open_list() end
        end
    end
    local ok, done = pcall(vise.native.call, "PLAYER::_GET_HAS_INTERACTION_BEEN_COMPLETED", "i32->b", id)
    local raw = (if ok then tostring(done) else "ERR") .. "/exists=" .. tostring(Prompt.exists(id))
    if raw ~= raw_done then
        log("prompt raw: " .. tostring(raw_done) .. " -> " .. raw)
        raw_done = raw
    end
    for _, button in { "A", "B", "X", "Y" } do
        local ok_b, pressed = pcall(vise.input.pad_just_pressed, button)
        if ok_b and pressed == true then log("pad " .. button .. " pressed while the prompt is up (raw " .. raw .. ")") end
    end
    if Prompt.pressed(id) then
        log("prompt PRESSED" .. (if carrying then " while carrying" else ""))
        if carrying then
            -- the same held Y that picked it up must not set it straight down again
            if carried_for >= 1.0 then set_down() else log("press ignored: just picked up") end
            return
        end
        -- Yought's ask: a tap looks inside, a hold carries. The game reports the press at
        -- once, so the controller button is watched from here: let go early = tap.
        local ok_y, down = pcall(vise.input.pad_is_down, "Y")
        if ok_y and down == true then
            y_held = 0.0
        elseif not ListMenu.is_open() then
            open_list()   -- keyboard, or the button is already up: open at once
        end
    end
end

local function list_tick()
    local event, picked = ListMenu.update()
    if event == nil then return end
    log("cooler list: " .. event .. " row " .. tostring(picked))
    if event == "picked" and picked ~= nil then
        if picked == PICK_UP_ROW then
            pick_up()
        elseif picked == #MOCK then
            ListMenu.close()
        else
            hint("Picked: " .. MOCK[picked] .. " (test only).")
        end
    end
end

vise.on_tick(function(dt: number)
    if not vise.native.available() then return end
    if not announced then
        announced = true
        log("cooler test loaded. Num 8 = set down / pick up / set down, Num 9 = next way to fill the ring")
    end
    look_for(dt)
    prompt_tick(dt)
    list_tick()
    if vise.input.just_pressed("NUMPAD8") then
        if carrying then
            set_down()
        elseif cooler then
            pick_up()
        elseif not asked_at then
            place()
        end
    end
    if vise.input.just_pressed("NUMPAD9") then
        ring_i = ring_i % #RINGS + 1
        log("ring way " .. tostring(ring_i) .. ": " .. RINGS[ring_i])
        hint(string.format("Ring way %d of %d (%s). Hold Y on the cooler and watch the icon.", ring_i, #RINGS, RINGS[ring_i]))
    end
end)

vise.on_unload(function()
    remove_cooler("script unloaded")
end)
