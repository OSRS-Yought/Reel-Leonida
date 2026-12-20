-- reel_leonida/game/cooler_prop: the cooler as an object in the world.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- The prop is a cooler of the game's own (see MODEL). Tried in game 2026-12-18
-- (research/cooler-prop): VISE's create call queues the object and gives no handle, so it
-- is found again by model near the spot; a prompt on it shows on Y and reads.
--
-- Carrying is the game's own (research/carry-native, tried in game 2026-12-18): load a
-- carry style, mark the cooler carriable, then name the player as its carrier. With style
-- 0x0D46CA60 the character holds it in both hands and the game draws its own THROW and
-- PUT DOWN (hold) prompts and does the put-down itself. The game offers no PICK UP of its
-- own on a prop made this way, so the mod's prompt asks for the pick-up.
--
-- What is in the cooler lives in inventory/cooler and the save. This file is only the box.

local Guard = require("reel_leonida/game/guard")

local M = {}

-- The fishing hangout's cooler: lidded, full of ice, and the one the keep-fish clips are
-- written for (game/cooler_store). 02a is the same cooler in another finish. Before
-- 2026-12-19 this was prop_am_con_bag_player_fish_cooler_01a, which has no ice and no clips.
local MODEL = "prop_am_coolbox_02b"   -- research may swap it, see set_model
local FEET = 1.0                      -- the player's position is this far above the ground
local STYLE = 0x0D46CA60              -- the two-hands-in-front carry
-- The game's carry table (research/carry-internals) gives the old fish-cooler prop a carry of its own,
-- 0x2DF6A720, most likely the "med_fish_cooler" animations. Untried in game.
M.STYLE_BOX, M.STYLE_OWN = 0x0D46CA60, 0x2DF6A720
local NO_ONE = string.rep("\0", 16)
local FIND_EVERY, FIND_FOR = 0.25, 10.0
local STYLE_WAIT = 3.0                -- seconds to wait for the carry style to load
local CARRY_SETTLE = 1.5              -- seconds after a pick-up before "not carrying" counts

local call = Guard.call

local entity: string? = nil
local carried = false
local asked: { x: number, y: number, z: number, t: number, wait: number }? = nil
local dead: { [string]: boolean } = {}   -- removed coolers; the game still finds them for a moment
local ready = false                      -- the cooler has been marked carriable
local style_for = 0.0
local carried_for = 0.0
local pickable = true                    -- false while the game must not offer to pick it up

local function valid(h: any): boolean
    return type(h) == "string" and vise.native.handle_valid(h)
end

local function key(): string
    return vise.mm3_64(MODEL)
end

-- "none", "coming" (asked for, not there yet), "down" or "carried".
function M.state(): string
    if entity then return if carried then "carried" else "down" end
    return if asked then "coming" else "none"
end

function M.entity(): string?
    return entity
end

-- Where the cooler is, or nil.
function M.pos(): (number?, number?, number?)
    local h = entity
    if not h then return nil, nil, nil end
    local x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
    if type(x) ~= "number" then return nil, nil, nil end
    return x, y, z
end

function M.remove()
    local h = entity
    if h then
        dead[h] = true
        call("ENTITY::DELETE_ENTITY", "buf->", buffer.fromstring(h))
    end
    entity, carried, asked, ready = nil, false, nil, false
end

-- Asks the game for a cooler on the ground `ahead` metres in front of the player (to the
-- player's right when `side` is true). False when the game would not take the request.
function M.place(ped: string, ahead: number, side: boolean?): boolean
    M.remove()
    local x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    if type(x) ~= "number" then return false end
    local fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", ped)
    if type(fx) ~= "number" or type(fy) ~= "number" then fx, fy = 0, 1 end
    if side then fx, fy = fy, -fx end
    local px, py, pz = x + fx * ahead, y + fy * ahead, z - FEET
    if call("VISE::_CREATE_OBJECT", "u64,v3,b->i32", key(), px, py, pz, true) ~= 1 then return false end
    asked = { x = px, y = py, z = pz, t = 0.0, wait = 0.0 }
    return true
end

-- Research: use another prop from the next place() on.
function M.set_model(name: string)
    M.remove()
    MODEL = name
end

-- Research: carry the cooler with another style from the next pick-up on.
function M.set_style(style: number)
    if style == STYLE then return end
    STYLE = style
    ready, style_for = false, 0.0   -- load the new style and mark the cooler again
end

function M.style(): number
    return STYLE
end

-- Hands the cooler to the player: the game plays its own pick-up and carry. False when
-- there is no cooler down, it is not ready yet, or the game refused.
function M.pick_up(ped: string): boolean
    local h = entity
    if not h or carried or not ready then return false end
    call("ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,i32,b->", h, 0x20000, true)
    call("TASK::TASK_CARRIABLE", "h,u32,h,i32,i32->", h, STYLE, ped, 0, 0)
    if Guard.off("TASK::TASK_CARRIABLE") then return false end
    carried, carried_for = true, 0.0
    return true
end

-- Whether the game may pick the cooler up. Off while a fish is in the hand: on the
-- hangout cooler the game drew a pick-up of its own beside STORE FISH, and taking it
-- dropped the fish (2026-12-19). Clearing the carriable mark is the try; whether that
-- takes the game's prompt away is not yet seen in game.
function M.set_pickable(on: boolean)
    if on == pickable then return end
    pickable = on
    local h = entity
    if not h or carried then return end
    -- Clearing the carriable mark alone left the game's prompt up (in game 2026-12-19),
    -- so the game is also told to hold back its interactions with the cooler. Signatures
    -- from VISE's native sweep; whether this also takes the mod's own prompt is the test.
    local function slots(): string
        local t = {}
        for i = 0, 3 do
            table.insert(t, tostring(call("ENTITY::_GET_ENTITY_INTERACTION_ENABLED", "h,i32->b", h, i)))
        end
        return table.concat(t, " ")
    end
    local before = slots()
    call("ENTITY::_PREVENT_ENTITY_INTERACTION", "h,b->", h, not on)
    vise.log(string.format("[reel] cooler interactions %s: slots %s -> %s", if on then "allowed" else "held back", before, slots()))
    if on then
        ready, style_for = false, 0.0   -- mark it carriable again
    else
        call("ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,i32,b->", h, 0, false)
        ready = false
    end
end

-- Loads the carry style and marks a cooler that has just turned up as carriable.
local function make_ready(dt: number, ped: string)
    local h = entity
    if not h or ready or carried or not pickable then return end
    if style_for == 0 then call("TASK::_REQUEST_CARRIABLE_CONFIG", "u32,h->", STYLE, ped) end
    style_for += dt
    local loaded = call("TASK::_HAS_REQUESTED_CARRIABLE_CONFIG_LOADED", "u32,h->b", STYLE, ped)
    if loaded ~= true and style_for < STYLE_WAIT then return end
    call("ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,i32,b->", h, 0, true)
    call("TASK::TASK_CARRIABLE", "h,u32,h,i32,i32->", h, STYLE, NO_ONE, 0, 0)
    ready = not Guard.off("TASK::TASK_CARRIABLE")
    style_for = 0.0
    -- TRY (2026-12-19): once marked carriable, the hangout cooler shows an unlabelled
    -- pick-up of the game's own beside the mod's prompt. _PREVENT_ENTITY_INTERACTION did
    -- not take it away. The game reports slot 2 as on: switch off every slot that is on.
    local t, after = {}, {}
    for i = 0, 7 do
        local on = call("ENTITY::_GET_ENTITY_INTERACTION_ENABLED", "h,i32->b", h, i)
        table.insert(t, tostring(on))
        if on == true then call("ENTITY::_SET_ENTITY_INTERACTION_ENABLED", "h,i32,b,b->", h, i, false, false) end
        table.insert(after, tostring(call("ENTITY::_GET_ENTITY_INTERACTION_ENABLED", "h,i32->b", h, i)))
    end
    vise.log("[reel] cooler ready; slots " .. table.concat(t, " ") .. " -> " .. table.concat(after, " "))
end

-- Call every tick with the player. Returns "found" on the tick the asked-for cooler turns
-- up, "picked_up" when the player took it with a prompt of the game's own, "put_down" when the player has let go of a carried cooler (the game's PUT DOWN or
-- THROW), "lost" when it never came or is gone from the world, else nil.
function M.tick(dt: number, ped: string?): string?
    local a = asked
    if a and not entity then
        a.t += dt
        a.wait -= dt
        if a.wait > 0 then return nil end
        a.wait = FIND_EVERY
        for _, mission in { true, false } do
            local ok, h = pcall(vise.native.call, "OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h",
                a.x, a.y, a.z, 3.0, key(), 0, mission)
            if ok and valid(h) and not dead[h] then
                entity, asked, carried, ready, style_for = h, nil, false, false, 0.0
                return "found"
            end
        end
        if a.t >= FIND_FOR then
            asked = nil
            return "lost"
        end
        return nil
    end
    local h = entity
    if h and call("ENTITY::DOES_ENTITY_EXIST", "h->b", h) == false then
        entity, carried, ready = nil, false, false
        return "lost"
    end
    if h and ped then
        make_ready(dt, ped)
        if not carried and call("PED::_GET_FIRST_ENTITY_PED_IS_CARRYING", "h->h", ped) == h then
            carried, carried_for = true, CARRY_SETTLE
            return "picked_up"
        end
        if carried then
            carried_for += dt
            if carried_for >= CARRY_SETTLE
                and call("ENTITY::_GET_IS_CARRYING_SOMETHING", "h->b", ped) == false then
                carried = false
                return "put_down"
            end
        end
    end
    return nil
end

return M
