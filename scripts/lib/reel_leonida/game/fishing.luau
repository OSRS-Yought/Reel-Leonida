-- reel_leonida/game/fishing: the game adapter for fishing state.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- The only place that calls game functions for fishing. Every call goes through
-- game/guard: the first failure is logged once, that one call is switched off, and callers
-- get nil. Call these from a tick only.

local Guard = require("reel_leonida/game/guard")

local M = {}

local call = Guard.call

local function valid(h: any): boolean
    return h ~= nil and vise.native.handle_valid(h)
end

function M.player_ped(): string?
    local ped = call("PLAYER::PLAYER_PED_ID", "->h")
    return if valid(ped) then ped else nil
end

-- An entity's model ID as "0x" + 16 upper-case hex digits, the form data/species uses.
function M.model(entity: string): string?
    local model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", entity)
    if model == nil then return nil end
    local text = string.upper(tostring(model)):gsub("^0X", "0x")
    return text
end

-- True while a rod with tackle on the line is in the player's hand.
function M.rod_out(ped: string): boolean
    local rod = call("WEAPON::GET_CURRENT_PED_WEAPON_ENTITY_INDEX", "h,i32->h", ped, 0)
    if not valid(rod) then return false end
    return valid(call("OBJECT::_GET_FISHING_TACKLE_ENTITY", "h->h", rod))
end

-- The ped the player is carrying, and its model ID as "0x..." text. A landed fish is a
-- carried ped, but so are other things the game lets you carry (seen in testing), so the
-- caller must check the model or the plugin's catch record before treating it as a fish.
function M.carried_ped(ped: string): (string?, string?)
    local carried = call("PED::_GET_FIRST_ENTITY_PED_IS_CARRYING", "h->h", ped)
    if not valid(carried) then return nil, nil end
    if call("ENTITY::IS_ENTITY_A_PED", "h->b", carried) ~= true then return nil, nil end
    return carried, M.model(carried)
end

-- The tackle (lure or bait) on the rod in the player's hand, as model ID text.
function M.lure_model(ped: string): string?
    local rod = call("WEAPON::GET_CURRENT_PED_WEAPON_ENTITY_INDEX", "h,i32->h", ped, 0)
    if not valid(rod) then return nil end
    local tackle = call("OBJECT::_GET_FISHING_TACKLE_ENTITY", "h->h", rod)
    if not valid(tackle) then return nil end
    return M.model(tackle)
end

-- Removes a fish from the world, as a keep does. True when the game took the delete.
-- DELETE_ENTITY takes a pointer to the handle, so the handle goes in as its 16 bytes.
-- Round 1 (research/0.1-probe): this alone removes a held fish, ends the carry, closes
-- the game's catch card and leaves the player free to move and cast. The probe only
-- looked half a second later, so whether the fish is gone within the same tick is not
-- known; this does not wait for it. False only when the fish handle is bad or the game
-- call itself fails.
function M.remove_fish(fish: string): boolean
    if not valid(fish) then return false end
    if call("ENTITY::DOES_ENTITY_EXIST", "h->b", fish) == false then return true end
    call("ENTITY::DELETE_ENTITY", "buf->", buffer.fromstring(fish))
    return not Guard.off("ENTITY::DELETE_ENTITY")
end

-- Whether an entity is still in the world. Nil when the game cannot be asked.
function M.exists(entity: string): boolean?
    local yes = call("ENTITY::DOES_ENTITY_EXIST", "h->b", entity)
    return if type(yes) == "boolean" then yes else nil
end

-- In-game hour, 0 to 23.
function M.clock_hour(): number?
    local hour = call("CLOCK::GET_CLOCK_HOURS", "->i32")
    return if type(hour) == "number" then hour else nil
end

return M
