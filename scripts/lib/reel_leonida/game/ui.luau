-- reel_leonida/game/ui: everything the mod puts on screen, through VISE's own libraries.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- Shaped by what was tried in game on 2026-12-18:
--   * a prompt on a held fish draws inside the game's catch card, but the game never
--     reports its press there, so the KEEP press is read from the buttons (Ui.keep_pressed);
--   * a prompt on a prop (the cooler) shows on Y and its press is reported normally;
--     a second line on X takes the game's own entity prompt (2026-12-20);
--   * the pause-menu row VISE offers cannot be selected, so there is no pause entry in 0.1;
--   * a person's focus menu takes a row of our own on X (Ui.row_add);
--   * VISE's hint box stops all game input while it shows, so messages use the subtitle line.
-- No native menu is hooked.

local Guard = require("reel_leonida/game/guard")
local Prompt = require("prompt_helpers")
local GameUI = require("game_ui")

local M = {}

export type RowHandle = { group: number, row: number }
export type ListRow = { text: string, enabled: boolean? }

local NO_ENTITY = string.rep("\0", 16)
local GROUP_KIND = 0x40D33625   -- the ordinary-person menu: the person's own rows stay
local ROW_ON_X = 0x7C4E820A

local prompts: { [number]: boolean } = {}
local blips: { [number]: boolean } = {}
local rows: { [RowHandle]: boolean } = {}
local row_was_done: { [RowHandle]: boolean } = {}
local list_up = false

-- ---------------------------------------------------------------- card

-- A line of words at the bottom of the screen (the game's subtitle line). It does not
-- take the controls. VISE's hint box does: it stops all input while it is up (seen in
-- game 2026-12-18), so the mod never uses it.
function M.card(title: string, body: string, seconds: number?)
    local text = if title == "" then body else title .. ": " .. body
    Guard.try("ui.subtitle", vise.subtitle.show, text, math.floor((seconds or 5) * 1000))
end

function M.card_clear()
    pcall(vise.subtitle.clear)
end

-- ---------------------------------------------------------------- prompts

function M.prompt_on(entity: string, text: string, ox: number?, oy: number?, oz: number?): number?
    local id = Guard.try("ui.prompt", Prompt.on, entity, text, ox, oy, oz)
    if type(id) ~= "number" then return nil end
    prompts[id] = true
    return id
end

function M.prompt_at(x: number, y: number, z: number, text: string): number?
    local id = Guard.try("ui.prompt", Prompt.at, x, y, z, text)
    if type(id) ~= "number" then return nil end
    prompts[id] = true
    return id
end

-- A prompt in the game's own button list at the bottom right of the screen (where the
-- catch card has THROW BACK). This is the one that draws on the catch card: found
-- 2026-12-18 by running the Round 1 probe beside the mod. A prompt put on the fish with
-- prompt_on is created but never drawn there.
function M.hud_prompt(text: string): number?
    local ok, id = pcall(vise.gameui.prompt, text)
    if ok and type(id) == "number" then return id end
    return nil
end

function M.hud_prompt_pressed(id: number): boolean
    local ok, pressed = pcall(vise.gameui.prompt_pressed, id)
    return ok and pressed == true
end

function M.hud_prompt_hide(id: number)
    pcall(vise.gameui.prompt_hide, id)
end

function M.prompt_pressed(id: number): boolean
    return Guard.try("ui.prompt_pressed", Prompt.pressed, id) == true
end

function M.prompt_text(id: number, text: string)
    Guard.try("ui.prompt_text", Prompt.set_text, id, text)
end

function M.prompt_alive(id: number): boolean
    return prompts[id] == true and Guard.try("ui.prompt_alive", Prompt.exists, id) == true
end

function M.prompt_remove(id: number)
    prompts[id] = nil
    pcall(Prompt.remove, id)
end

-- ---------------------------------------------------------------- the game's own prompts on a thing

-- An ENTITY interaction (PLAYER::_REGISTER_ENTITY_INTERACTION), the kind a car trunk's
-- STORAGE line is. Seen in game 2026-12-20: its button comes from the player action the
-- settings block names, so the trunk's Storage entry and action put it on X; it stacks as
-- a second line under a plain prompt (M.prompt_on, on Y). Two plain prompts on one thing
-- never show together, and no entity prompt on Y showed beside the X one.
-- Blocks, from the research thread's reading of the native: A = target (+0x00 the entity,
-- +0x24 kind, 2 = an entity); B = settings (+0x04 prompt entry, +0x60 player action).
-- Two calls with the same blocks give the same id.
M.ON_X_STORAGE = { 0x04, 0xA4E4CCC4, 0x60, 0xD84800EA }
-- The trunk's Storage entry is only offered from one side of the thing (the cooler's line
-- showed from its front only, in game 2026-12-20). In the prompt table its conditions are
-- those of entry 0x9816E5D3 (a "Stow" line, same button and press) plus two of one kind
-- (type 0xD0BEDCFA) that only the trunk entries have: read as the side rule. Same action,
-- so still X. TRIED 2026-12-20: no line showed at all with it. Kept as a record.
M.ON_X_ANY_SIDE = { 0x04, 0x9816E5D3, 0x60, 0xD84800EA }

local entity_prompts: { [number]: boolean } = {}
local entity_was_done: { [number]: boolean } = {}

local function c_text(text: string): buffer
    local b = buffer.create(#text + 1)
    buffer.writestring(b, 0, text)
    return b
end

-- `writes`: u32s for the settings block, as offset, value, offset, value...
-- `at`: a point on the thing, in its own axes, for the prompt to belong to (target kind 3,
-- "entity + offset", from the same reading). Without it the prompt belongs to the thing's
-- origin, and the cooler's STORAGE line then showed from its front side only (in game
-- 2026-12-20).
function M.entity_prompt_on(entity: string, text: string, writes: { number }, at: { number }?, flags: { number }?): number?
    local a, b = buffer.create(0x40), buffer.create(0x100)
    buffer.writestring(a, 0, entity)
    buffer.writeu32(a, 0x24, 2)
    if at then
        buffer.writef32(a, 0x10, at[1])
        buffer.writef32(a, 0x14, at[2])
        buffer.writef32(a, 0x18, at[3])
        buffer.writeu32(a, 0x24, 3)
    end
    for i = 1, #writes, 2 do buffer.writeu32(b, writes[i], writes[i + 1]) end
    local id = Guard.try("ui.entity_prompt", vise.native.call, "PLAYER::_REGISTER_ENTITY_INTERACTION", "buf,buf->i32", a, b)
    if type(id) ~= "number" or id == 0 then return nil end
    entity_prompts[id] = true
    entity_was_done[id] = nil
    pcall(vise.native.call, "VISE::_SET_INTERACTION_PROMPT_TEXT", "i32,buf->", id, c_text(text))
    for _, f in flags or {} do pcall(vise.native.call, "PLAYER::_ADD_INTERACTION_OPTION_FLAG", "i32,u32->", id, f) end
    pcall(vise.native.call, "PLAYER::_INCLUDE_INTERACTION", "i32->", id)
    pcall(vise.native.call, "PLAYER::_GRANT_INTERACTION", "i32->", id)
    return id
end

function M.entity_prompt_text(id: number, text: string)
    pcall(vise.native.call, "VISE::_SET_INTERACTION_PROMPT_TEXT", "i32,buf->", id, c_text(text))
end

-- True once per press (the game keeps reporting it done for a while after).
function M.entity_prompt_pressed(id: number): boolean
    local ok, done = pcall(vise.native.call, "PLAYER::_GET_HAS_INTERACTION_BEEN_COMPLETED", "i32->b", id)
    local now = ok and done == true
    local before = entity_was_done[id] == true
    entity_was_done[id] = if now then true else nil
    return now and not before
end

function M.entity_prompt_remove(id: number)
    entity_prompts[id] = nil
    entity_was_done[id] = nil
    pcall(vise.native.call, "PLAYER::_UNREGISTER_STANDALONE_INTERACTION", "i32->", id)
end

-- The KEEP press while the catch card is up: pad A, or Shift on the keyboard (the glyphs
-- the game draws for a prompt on the held fish).
-- Whether the button a prop's prompt sits on (pad Y) is down right now.
function M.prompt_button_down(): boolean
    local ok, down = pcall(vise.input.pad_is_down, "Y")
    if ok and down == true then return true end
    local ok_key, key = pcall(vise.input.is_down, "F")
    return ok_key and key == true
end

function M.keep_pressed(): boolean
    local ok_pad, pad = pcall(vise.input.pad_just_pressed, "A")
    if ok_pad and pad == true then return true end
    local ok_key, key = pcall(vise.input.just_pressed, "SHIFT")
    return ok_key and key == true
end

-- ---------------------------------------------------------------- blips

-- `style` and `sprite` are the game's own blip style and icon hashes; without them the
-- blip is a plain waypoint.
function M.blip(x: number, y: number, z: number, name: string, style: number?, sprite: number?, scale: number?): number?
    local id = Guard.try("ui.blip", GameUI.map.blip, { x, y, z }, { text = name, style = style, sprite = sprite, scale = scale })
    if type(id) ~= "number" then return nil end
    blips[id] = true
    return id
end

function M.blip_remove(id: number)
    blips[id] = nil
    pcall(GameUI.map.remove_blip, id)
end

-- ---------------------------------------------------------------- people

-- The person the player faces or engages; nil for no one, an invalid handle, or the player.
function M.focus_target(player: string): string?
    local out = buffer.create(16)
    local found = Guard.call("PLAYER::GET_PLAYER_INTERACTION_TARGET_ENTITY", "i32,buf,b,b->b", 0, out, false, false)
    if found ~= true then return nil end
    local target = buffer.tostring(out)
    if #target ~= 16 or target == NO_ENTITY or target == player then return nil end
    if Guard.call("ENTITY::DOES_ENTITY_EXIST", "h->b", target) ~= true then return nil end
    return target
end

-- Adds one row of our own to that person's focus menu, on the X button.
function M.row_add(ped: string, text: string): RowHandle?
    local group = Guard.call("PLAYER::_REGISTER_INTERACTION_GROUP", "u32,v3,h,v3,b,b,i32,b,b->i32",
        GROUP_KIND, 0, 0, 0, ped, 0, 0, 0, false, false, 0, false, false)
    if type(group) ~= "number" or group == 0 then return nil end
    local row = Guard.call("PLAYER::_ADD_INTERACTION_OPTION", "i32,u32->i32", group, ROW_ON_X)
    if type(row) ~= "number" or row == 0 then
        pcall(vise.native.call, "PLAYER::_UNREGISTER_INTERACTION_GROUP", "i32->", group)
        return nil
    end
    Guard.try("ui.row_text", Prompt.set_text, row, text)
    Guard.call("PLAYER::_INCLUDE_INTERACTION", "i32->", row)
    Guard.call("PLAYER::_GRANT_INTERACTION", "i32->", row)
    local handle: RowHandle = { group = group, row = row }
    rows[handle] = true
    return handle
end

-- True once per press of the row. Poll every tick.
function M.row_pressed(handle: RowHandle): boolean
    if not rows[handle] then return false end
    local done = Guard.call("PLAYER::_GET_HAS_INTERACTION_BEEN_COMPLETED", "i32->b", handle.row) == true
    local was = row_was_done[handle] == true
    row_was_done[handle] = done
    return done and not was
end

function M.row_remove(handle: RowHandle)
    if not rows[handle] then return end
    rows[handle] = nil
    row_was_done[handle] = nil
    pcall(vise.native.call, "PLAYER::_UNREGISTER_STANDALONE_INTERACTION", "i32->", handle.row)
    pcall(vise.native.call, "PLAYER::_UNREGISTER_INTERACTION_GROUP", "i32->", handle.group)
end

-- ---------------------------------------------------------------- list (the fridge-style menu)

-- At most 12 rows (the game's limit). The highlight starts on the first row that can be
-- picked. A pick closes the list and calls `on_pick` with the row number (open it again
-- from there to keep it up); B closes it and calls `on_close`.
--
-- The list goes through GameUI.menu, not list_menu_helpers directly: GameUI.update reads
-- the list's buttons each tick, so a second reader never sees a press (found in game
-- 2026-12-18: the rows showed and no pick arrived).
function M.list_open(list: { ListRow }, on_pick: (row: number) -> (), on_close: (() -> ())?): boolean
    if #list == 0 then return false end
    local first = 1
    for i, row in list do
        if row.enabled ~= false then
            first = i
            break
        end
    end
    local rows = {}
    for i, row in list do rows[i] = { text = row.text, enabled = row.enabled ~= false } end
    local opened = Guard.try("ui.list", GameUI.menu, rows, {
        highlight = first,
        on_select = function(row: number)
            list_up = false
            on_pick(row)
        end,
        on_cancel = function()
            list_up = false
            if on_close then on_close() end
        end,
    })
    list_up = opened == true
    return list_up
end

function M.list_is_open(): boolean
    return list_up
end

function M.list_close()
    if not list_up then return end
    list_up = false
    pcall(GameUI.close_menu)
end

-- ---------------------------------------------------------------- every tick, and the end

-- Once per tick, before anything else in the UI.
-- Text labels: the game's own words by key. An override stays until it is cleared.
function M.label_set(key: number, text: string): boolean
    local ok, r = pcall(vise.native.call, "VISE::_SET_TEXT_LABEL", "u32,str->b", key, text)
    return ok and r == true
end

function M.label_clear(key: number)
    pcall(vise.native.call, "VISE::_CLEAR_TEXT_LABEL", "u32->b", key)
end

function M.tick()
    pcall(GameUI.update)
end

-- Removes every prompt, blip, row and list this mod made.
function M.close_all()
    for id in table.clone(prompts) do M.prompt_remove(id) end
    for id in table.clone(entity_prompts) do M.entity_prompt_remove(id) end
    for id in table.clone(blips) do M.blip_remove(id) end
    for handle in table.clone(rows) do M.row_remove(handle) end
    M.list_close()
end

return M
