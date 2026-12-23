-- reel_leonida/persist/save: the save as text, with a version.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- Plain text, one record per line, fields split by "|". It has to fit a story-save blob
-- of 4,096 bytes.
--
--   RL|1                         header and version
--   C|12                         cooler capacity
--   K|x|y|z|heading              where the cooler was left; K|carried while it is in the hands
--   K|x|y|z|heading|V|record     the same while it is in a vehicle: record names the vehicle and
--                                the cooler's place in it (game/cooler_prop load_record; no "|" in it)
--                                (no K line: the player has not had a cooler yet)
--   F|species|oz|g|size class|lure|x|y|z|day|hour|unix|spoil   one fish (g = game, e = estimated;
--                                                             spoil: 0 landed, 1 Good, 2 Spoiled)
--   V|where|species|oz|...       one fish lying in a vehicle's storage: the F fields after `where`,
--                                which names the vehicle and the fish there (the entry script's own
--                                text; no "|" in it)
--   G|133791234567890000         the run of the game that wrote this save (a number the fish-carry
--                                plugin gives, different on every launch): a save read back in
--                                another run means the game was restarted in between
--   M|4012                       the market's last day
--   s|rusty_anchor/salt|3000     fish of a water sold to a buyer lately, x 1000
--   m|salt|850                   (older saves: a whole-map multiplier; read and dropped)
--   T|species|caught|sold        the player's record for one species (fish weighed, fish sold)
--
-- A line that starts with a letter this version does not know is kept and written back
-- unchanged, so an older build does not destroy what a newer build of the same version
-- added. A save from a newer VERSION is refused whole: the caller keeps it untouched.
-- No game calls in this file.

local Fish = require("reel_leonida/inventory/fish")
local Tuning = require("reel_leonida/data/tuning")

local M = {}

M.VERSION = 1

-- MIGRATIONS[n] turns a version n state into a version n + 1 state. None yet.
M.MIGRATIONS = {} :: { [number]: (any) -> any }

function M.empty(): any
    return {
        version = M.VERSION,
        cooler = { capacity = Tuning.COOLER_CAPACITY, fish = {} },
        market = { last_day = 0, sold = {} },
        tally = {},   -- [species] = { caught = n, sold = n }
    }
end

-- A field can never hold a separator or a line break.
local function clean(v: any): string
    if v == nil then return "" end
    return (string.gsub(tostring(v), "[|\r\n]", " "))
end

local function whole(n: number): string
    return string.format("%d", n)
end

function M.encode(state: any): string
    local lines = { "RL|" .. whole(M.VERSION), "C|" .. whole(state.cooler.capacity) }
    local at = state.cooler.at
    if at == "carried" then
        table.insert(lines, "K|carried")
    elseif type(at) == "table" then
        local line = string.format("K|%.2f|%.2f|%.2f|%.1f", at.x, at.y, at.z, at.heading or 0)
        if type(at.veh) == "string" and at.veh ~= "" and not string.find(at.veh, "[|\n]") then
            line ..= "|V|" .. at.veh
        end
        table.insert(lines, line)
    end
    local function fish_fields(f: any): string
        return table.concat({
            clean(f.species), whole(f.oz), if f.source == "game" then "g" else "e",
            clean(f.size_class), clean(f.lure),
            string.format("%.1f", f.x), string.format("%.1f", f.y), string.format("%.1f", f.z),
            whole(f.day), whole(f.hour), whole(f.unix),
            string.format("%.3f", if type(f.spoil) == "number" and f.spoil == f.spoil then f.spoil else 0),
        }, "|")
    end
    for _, f in state.cooler.fish do
        table.insert(lines, "F|" .. fish_fields(f))
    end
    for _, s in state.stowed or {} do
        table.insert(lines, "V|" .. clean(s.where) .. "|" .. fish_fields(s.fish))
    end
    if type(state.session) == "string" and string.match(state.session, "^%d+$") then
        table.insert(lines, "G|" .. state.session)
    end
    table.insert(lines, "M|" .. whole(state.market.last_day))
    local sold_keys = {}
    for k in state.market.sold or {} do table.insert(sold_keys, k) end
    table.sort(sold_keys)
    for _, k in sold_keys do
        table.insert(lines, "s|" .. clean(k) .. "|" .. whole(math.floor(state.market.sold[k] * 1000 + 0.5)))
    end
    local species = {}
    for name in state.tally or {} do table.insert(species, name) end
    table.sort(species)
    for _, name in species do
        local t = state.tally[name]
        table.insert(lines, table.concat({ "T", clean(name), whole(t.caught or 0), whole(t.sold or 0) }, "|"))
    end
    for _, raw in state.extra or {} do table.insert(lines, raw) end
    return table.concat(lines, "\n") .. "\n"
end

local function split(line: string): { string }
    local out = {}
    for field in string.gmatch(line .. "|", "([^|]*)|") do table.insert(out, field) end
    return out
end

local function int(text: string?): number?
    if text == nil or not string.match(text, "^%-?%d+$") then return nil end
    return tonumber(text)
end

local function num(text: string?): number?
    if text == nil or not string.match(text, "^%-?%d+%.?%d*$") then return nil end
    return tonumber(text)
end

local function text_or_nil(text: string?): string?
    return if text ~= nil and text ~= "" then text else nil
end

-- Returns the state, or nil and why: "bad_header", "newer_version", "bad_line <n>".
function M.decode(text: any): (any?, string?)
    if type(text) ~= "string" then return nil, "bad_header" end
    local lines = {}
    for _, line in string.split(text, "\n") do
        table.insert(lines, (string.gsub(line, "\r$", "")))
    end
    local version = int(string.match(lines[1] or "", "^RL|(.+)$"))
    if version == nil or version < 1 then return nil, "bad_header" end
    if version > M.VERSION then return nil, "newer_version" end

    local state = M.empty()
    state.version = version
    local extra: { string } = {}
    for n = 2, #lines do
        local line = lines[n]
        if line ~= "" then
            local f = split(line)
            local kind = f[1]
            local bad = "bad_line " .. tostring(n)
            if kind == "C" then
                local capacity = int(f[2])
                if capacity == nil or capacity < 0 then return nil, bad end
                state.cooler.capacity = capacity
            elseif kind == "K" then
                if f[2] == "carried" then
                    state.cooler.at = "carried"
                else
                    local x, y, z, heading = num(f[2]), num(f[3]), num(f[4]), num(f[5])
                    if x == nil or y == nil or z == nil then return nil, bad end
                    state.cooler.at = { x = x, y = y, z = z, heading = heading or 0,
                        veh = if f[6] == "V" and f[7] and f[7] ~= "" then f[7] else nil }
                end
            elseif kind == "F" or kind == "V" then
                local o = if kind == "V" then 1 else 0   -- a V line has `where` before the fish
                local source = if f[4 + o] == "g" then "game" elseif f[4 + o] == "e" then "estimated" else nil
                local oz, x, y, z = int(f[3 + o]), num(f[7 + o]), num(f[8 + o]), num(f[9 + o])
                local day, hour, unix = int(f[10 + o]), int(f[11 + o]), int(f[12 + o])
                if source == nil or oz == nil or x == nil or y == nil or z == nil or day == nil or hour == nil
                    or unix == nil then
                    return nil, bad
                end
                local fish = Fish.new({ species = f[2 + o], oz = oz, source = source, size_class = text_or_nil(f[5 + o]),
                    lure = text_or_nil(f[6 + o]), x = x, y = y, z = z, day = day, hour = hour, unix = unix,
                    spoil = num(f[13 + o]) })   -- not in saves from before fish spoiled: Fresh
                if fish == nil then return nil, bad end
                if kind == "V" then
                    state.stowed = state.stowed or {}
                    table.insert(state.stowed, { where = f[2], fish = fish })
                else
                    table.insert(state.cooler.fish, fish)
                end
            elseif kind == "G" then
                if f[2] == nil or not string.match(f[2], "^%d+$") then return nil, bad end
                state.session = f[2]
            elseif kind == "M" then
                local day = int(f[2])
                if day == nil then return nil, bad end
                state.market.last_day = day
            elseif kind == "m" then
                -- a whole-map multiplier per water, from before demand was per buyer: read and dropped
                if int(f[3]) == nil or (f[2] ~= "salt" and f[2] ~= "fresh") then return nil, bad end
            elseif kind == "s" then
                local thousandths = int(f[3])
                if thousandths == nil or thousandths < 0 or f[2] == nil or not string.match(f[2], "^[^/|]+/%a+$") then return nil, bad end
                state.market.sold[f[2]] = thousandths / 1000
            elseif kind == "T" then
                local caught, sold = int(f[3]), int(f[4])
                if f[2] == nil or f[2] == "" or caught == nil or sold == nil or caught < 0 or sold < 0 then return nil, bad end
                state.tally[f[2]] = { caught = caught, sold = sold }
            elseif string.match(line, "^%a") then
                table.insert(extra, line)   -- something a later build wrote: keep it as it is
            else
                return nil, bad
            end
        end
    end
    if #extra > 0 then state.extra = extra end

    for v = version, M.VERSION - 1 do
        local migrate = M.MIGRATIONS[v]
        if migrate then state = migrate(state) end
        state.version = v + 1
    end
    return state, nil
end

return M
