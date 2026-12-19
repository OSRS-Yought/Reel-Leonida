-- reel_leonida/game/ui: everything the mod puts on screen, through VISE's own libraries.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- Shaped by what was tried in game on 2026-12-18:
--   * a prompt on a held fish draws inside the game's catch card, but the game never
--     reports its press there, so the KEEP press is read from the buttons (Ui.keep_pressed);
--   * a prompt on a prop (the cooler) shows on Y and its press is reported normally;
--   * the pause-menu row VISE offers cannot be selected, so there is no pause entry in 0.1;
--   * a person's focus menu takes a row of our own on X (Ui.row_add);
--   * VISE's hint box stops all game input while it shows, so messages use the subtitle line.
-- No native menu is hooked.

local Guard = require("reel_leonida/game/guard")
local Prompt = require("prompt_helpers")
local GameUI = require("game_ui")
local ListMenu = require("list_menu_helpers")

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
local list_on_pick: ((row: number) -> ())? = nil
local list_on_close: (() -> ())? = nil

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

function M.prompt_on(entity: string, text: string): number?
    local id = Guard.try("ui.prompt", Prompt.on, entity, text)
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

-- The KEEP press while the catch card is up: pad A, or Shift on the keyboard (the glyphs
-- the game draws for a prompt on the held fish).
-- Whether the button a prop's prompt sits on (pad Y) is down right now.
function M.prompt_button_down(): boolean
    local ok, down = pcall(vise.input.pad_is_down, "Y")
    return ok and down == true
end

function M.keep_pressed(): boolean
    local ok_pad, pad = pcall(vise.input.pad_just_pressed, "A")
    if ok_pad and pad == true then return true end
    local ok_key, key = pcall(vise.input.just_pressed, "SHIFT")
    return ok_key and key == true
end

-- ---------------------------------------------------------------- blips

function M.blip(x: number, y: number, z: number, name: string): number?
    local id = Guard.try("ui.blip", GameUI.map.blip, { x, y, z }, { text = name })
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
-- picked. `on_pick` gets the row number; the list stays open until list_close or B.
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
    local opened = Guard.try("ui.list", ListMenu.open, rows, { stay_open = true, highlight = first })
    if opened ~= true then return false end
    list_on_pick = on_pick
    list_on_close = on_close
    return true
end

function M.list_set_enabled(row: number, on: boolean)
    Guard.try("ui.list_enable", ListMenu.set_enabled, row, on)
end

function M.list_is_open(): boolean
    local ok, open = pcall(ListMenu.is_open)
    return ok and open == true
end

function M.list_close()
    list_on_pick = nil
    list_on_close = nil
    pcall(ListMenu.close)
end

-- ---------------------------------------------------------------- every tick, and the end

-- Once per tick, before anything else in the UI.
function M.tick()
    pcall(GameUI.update)
    -- every tick, open or not: the list reads its buttons here and must see them let go
    local what, row = Guard.try("ui.list_update", ListMenu.update)
    if not list_on_pick and not list_on_close then return end
    if what ~= nil then vise.log("[reel] list event " .. tostring(what) .. " row " .. tostring(row)) end
    if what == "picked" and type(row) == "number" then
        local pick = list_on_pick
        if pick then pick(row) end
    elseif what == "back" or not M.list_is_open() then
        local close = list_on_close
        list_on_pick = nil
        list_on_close = nil
        if close then close() end
    end
end

-- Removes every prompt, blip, row and list this mod made.
function M.close_all()
    for id in table.clone(prompts) do M.prompt_remove(id) end
    for id in table.clone(blips) do M.blip_remove(id) end
    for handle in table.clone(rows) do M.row_remove(handle) end
    M.list_close()
end

return M
