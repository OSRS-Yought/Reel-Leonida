-- reel_leonida/game/fishing: the game adapter for fishing state.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- The only place that calls game functions for fishing. Every call here was proven
-- read-only in Phase 0 (research/phase0). Each one is guarded: the first failure is logged
-- once, that one call is switched off, and callers get nil. Call these from a tick only.

local M = {}

local disabled: { [string]: boolean } = {}

local function call(name: string, sig: string, ...: any): ...any
    if disabled[name] then return nil end
    local ok, a, b, c = pcall(vise.native.call, name, sig, ...)
    if not ok then
        disabled[name] = true
        vise.log("[reel] game call failed and is now off: " .. name .. " (" .. tostring(a) .. ")")
        return nil
    end
    return a, b, c
end

local function valid(h: any): boolean
    return h ~= nil and vise.native.handle_valid(h)
end

function M.player_ped(): string?
    local ped = call("PLAYER::PLAYER_PED_ID", "->h")
    return if valid(ped) then ped else nil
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
    local model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", carried)
    return carried, if model ~= nil then string.upper(tostring(model)):gsub("^0X", "0x") else nil
end

-- In-game hour, 0 to 23.
function M.clock_hour(): number?
    local hour = call("CLOCK::GET_CLOCK_HOURS", "->i32")
    return if type(hour) == "number" then hour else nil
end

return M
