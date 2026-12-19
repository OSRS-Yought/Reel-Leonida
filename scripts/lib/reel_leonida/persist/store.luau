-- reel_leonida/persist/store: where the save text is kept.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- The cooler belongs to a playthrough, so the save lives in the player's story saves
-- (vise.gameui.save_get / save_set, confirmed working in Round 1). VISE counts a
-- "generation" that goes up each time the player loads a story save; when it changes, the
-- state is read again, so an older save shows its own cooler. vise.storage (one file for
-- every playthrough) is only the fallback where story-save data is not available.
--
-- A save that cannot be used (written by a newer version, damaged, or not readable for
-- this load) is never written over: saving is switched off until the next load, the log
-- says why, and the raw text is copied to vise.storage under "quarantine".
--
-- The only persist file that touches VISE; every call goes through game/guard.

local Guard = require("reel_leonida/game/guard")
local Save = require("reel_leonida/persist/save")

local NAME = "Reel Leonida"   -- our name in story saves
local KEY = "save"            -- our key in vise.storage
local QUARANTINE = "quarantine"

local Store = {}
Store.__index = Store

function Store.new()
    return setmetatable({
        current = "story" :: string,   -- "story", "storage" or "off"
        why = nil :: string?,
        backend = nil :: string?,      -- "story" or "storage", once known
        gen = nil :: number?,          -- story-save generation last read
        storage_read = false,
        logged = {} :: { [string]: boolean },
    }, Store)
end

function Store:mode(): string
    return self.current
end

function Store:reason(): string?
    return self.why
end

function Store:_log_once(line: string)
    if self.logged[line] then return end
    self.logged[line] = true
    vise.log(line)
end

function Store:_off(reason: string, raw: string?)
    self.current, self.why = "off", reason
    vise.log("[reel] saving is off until the next load: " .. reason)
    if raw ~= nil then
        Guard.try("storage.set", vise.storage.set, QUARANTINE, raw)
    end
end

-- Turns stored text into a state, switching saving off when the text cannot be used.
function Store:_take(text: string?, backend: string): any
    self.current, self.why = backend, nil
    if text == nil then return Save.empty() end
    local state, err = Save.decode(text)
    if state == nil then
        self:_off(err or "bad_header", text)
        return Save.empty()
    end
    return state
end

-- Call every tick. Returns a state the first time, and again whenever the player has
-- loaded a story save. Nil otherwise.
function Store:poll(): any?
    if self.backend ~= "storage" then
        local gen, payload, err = Guard.try("gameui.save_get", vise.gameui.save_get, NAME)
        if type(gen) == "number" then
            self.backend = "story"
            if gen == self.gen then return nil end
            self.gen = gen
            if payload == nil and err ~= nil then
                -- the game could not read our data for this load; nil does not mean "none"
                self:_off(tostring(err), nil)
                return Save.empty()
            end
            return self:_take(payload, "story")
        end
        self.backend = "storage"
    end
    if self.storage_read then return nil end
    self.storage_read = true
    local text = Guard.try("storage.get", vise.storage.get, KEY)
    return self:_take(if type(text) == "string" then text else nil, "storage")
end

-- Stores the state. False and why when it was not stored.
function Store:write(state: any): (boolean, string?)
    if self.current == "off" then return false, self.why end
    local text = Save.encode(state)
    local ok, why
    if self.current == "story" then
        if self.gen == nil then return false, "not_loaded" end
        ok, why = Guard.try("gameui.save_set", vise.gameui.save_set, NAME, self.gen, text)
    else
        ok = Guard.try("storage.set", vise.storage.set, KEY, text)
    end
    if ok == true then return true, nil end
    local reason = tostring(why or "failed")
    self:_log_once("[reel] save not written: " .. reason)
    return false, reason
end

return Store
