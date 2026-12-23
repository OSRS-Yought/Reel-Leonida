-- reel_leonida/inventory/fish: one kept fish.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- No game calls in this file.

local M = {}

export type Fish = {
    species: string,                 -- model name, e.g. "crf_permit_generic_m_00"
    oz: number,                      -- whole ounces
    source: "game" | "estimated",
    size_class: string?,             -- "0x%08X", only from the game
    lure: string?,                   -- tackle model ID text
    x: number, y: number, z: number,
    day: number, hour: number,       -- in-game day index and hour
    unix: number,                    -- real time, vise.time.now()
    spoil: number,                   -- 0 landed, 1 where it turns Good, 2 Spoiled (inventory/freshness)
}
export type State = {
    version: number,
    cooler: { capacity: number, fish: { Fish } },
    market: { last_day: number, sold: { [string]: number } },   -- "<buyer id>/<water>" = fish sold there lately
}

local function number_or(v: any, fallback: number): number
    return if type(v) == "number" and v == v and math.abs(v) ~= math.huge then v else fallback
end

local function text_or_nil(v: any): string?
    return if type(v) == "string" and v ~= "" then v else nil
end

-- Builds a record. Refuses a missing species, a weight under one ounce, or a source other
-- than "game" or "estimated".
function M.new(fields: { [string]: any }): (Fish?, string?)
    if type(fields) ~= "table" then return nil, "no fields" end
    local species = fields.species
    if type(species) ~= "string" or species == "" then return nil, "no species" end
    local oz = fields.oz
    if type(oz) ~= "number" or oz ~= oz or oz == math.huge then return nil, "bad weight" end
    oz = math.floor(oz + 0.5)
    if oz < 1 then return nil, "bad weight" end
    local source = fields.source
    if source ~= "game" and source ~= "estimated" then return nil, "bad source" end
    return {
        species = species,
        oz = oz,
        source = source,
        size_class = text_or_nil(fields.size_class),
        lure = text_or_nil(fields.lure),
        x = number_or(fields.x, 0), y = number_or(fields.y, 0), z = number_or(fields.z, 0),
        day = math.floor(number_or(fields.day, 0)),
        hour = math.floor(number_or(fields.hour, 0)),
        unix = math.floor(number_or(fields.unix, 0)),
        spoil = math.clamp(number_or(fields.spoil, 0), 0, 2),
    }, nil
end

-- "16 lb 1 oz", "9 oz" under a pound. The game's catch card writes weights the same way.
function M.oz_text(oz: number): string
    if oz < 16 then return string.format("%d oz", oz) end
    return string.format("%d lb %d oz", oz // 16, oz % 16)
end

-- The weight as shown to the player. An estimate is always marked.
function M.weight_text(f: Fish): string
    local text = M.oz_text(f.oz)
    return if f.source == "game" then text else "≈ " .. text
end

return M
