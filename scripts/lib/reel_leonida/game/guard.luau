-- reel_leonida/game/guard: guarded game calls.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- Every call into the game or into VISE's game UI goes through here. The first failure of
-- a call is logged once, that one call (or feature) is switched off for the session, and
-- the caller gets nil. Nothing here ever raises into the tick.

local M = {}

local disabled: { [string]: boolean } = {}

local function fail(name: string, err: any)
    disabled[name] = true
    vise.log("[reel] game call failed and is now off: " .. name .. " (" .. tostring(err) .. ")")
end

-- A native call. Returns the native's results, or nil after a failure.
function M.call(name: string, sig: string, ...: any): ...any
    if disabled[name] then return nil end
    local ok, a, b, c = pcall(vise.native.call, name, sig, ...)
    if not ok then
        fail(name, a)
        return nil
    end
    return a, b, c
end

-- Any other call that can fail (vise.gameui.*, VISE's libraries), under a feature name.
function M.try(feature: string, fn: (...any) -> ...any, ...: any): ...any
    if disabled[feature] then return nil end
    local ok, a, b, c, d = pcall(fn, ...)
    if not ok then
        fail(feature, a)
        return nil
    end
    return a, b, c, d
end

-- True once that call or feature has failed and been switched off.
function M.off(name: string): boolean
    return disabled[name] == true
end

return M
