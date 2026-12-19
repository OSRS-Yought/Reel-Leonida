-- reel_leonida/ui/cooler_list: the rows shown when the player looks inside the cooler.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- Words only, no game calls. The rows go to the game's small list menu (game/ui). That
-- list has no title and takes at most 12 rows, so fish come nine to a page.
--
-- The game keeps every different row text for the whole session (VISE allows 64 KiB),
-- so rows stay short.

local Fish = require("reel_leonida/inventory/fish")
local Species = require("reel_leonida/data/species")
local Price = require("reel_leonida/economy/price")

local M = {}

export type Row = {
    text: string,
    enabled: boolean?,       -- false for a row that cannot be picked
    kind: string,            -- "title", "empty", "fish", "more", "release", "carry", "yes", "no"
    index: number?,          -- the fish's place in the cooler, for "fish" rows
}

local function name_of(f: any): string
    local s = Species.by_model[f.species]
    return if s then s.name else "Fish"
end

M.PAGE = 9   -- fish per page; the game's list takes 12 rows, three are ours

function M.title(cooler: any): string
    return string.format("COOLER %d/%d", cooler:count(), cooler.capacity)
end

local function pages(count: number): number
    return math.max(1, math.ceil(count / M.PAGE))
end

-- Adds the fish of `page` (1-based, wraps) through `text_of`, then MORE FISH when
-- there is another page.
local function fish_rows(rows: { Row }, fish: { any }, page: number, text_of: (any) -> string)
    local total = pages(#fish)
    local p = (math.floor(page) - 1) % total + 1
    for i = (p - 1) * M.PAGE + 1, math.min(#fish, p * M.PAGE) do
        table.insert(rows, { text = text_of(fish[i]), kind = "fish", index = i })
    end
    if total > 1 then table.insert(rows, { text = "MORE FISH", kind = "more" }) end
end

-- Looking inside: every fish with what the fish market pays for it today.
function M.rows(cooler: any, market: any, day: number, page: number?): { Row }
    local fish = cooler:list()
    if #fish == 0 then
        return {
            { text = "Empty. Catch something.", enabled = false, kind = "empty" },
            { text = "PICK UP COOLER", kind = "carry" },
        }
    end
    local rows: { Row } = {}
    fish_rows(rows, fish, page or 1, function(f)
        local s = Species.by_model[f.species]
        local water = if s then s.water else "salt"
        local price = Price.quote(f, s, 1.0, market:multiplier(f.species, water, day))
        local trend = market:trend(water)
        local arrow = if trend > 0 then " ▲" elseif trend < 0 then " ▼" else ""
        return string.format("%s · %s · $%d%s", name_of(f), Fish.weight_text(f), price, arrow)
    end)
    table.insert(rows, { text = "RELEASE A FISH", kind = "release" })
    -- for the keyboard, where the prompt cannot tell a tap from a hold
    table.insert(rows, { text = "PICK UP COOLER", kind = "carry" })
    return rows
end

-- Choosing which fish to let go.
function M.release_rows(cooler: any, page: number?): { Row }
    local rows: { Row } = {}
    fish_rows(rows, cooler:list(), page or 1, function(f)
        return "RELEASE " .. name_of(f) .. " · " .. Fish.weight_text(f)
    end)
    return rows
end

-- The yes or no step before a fish is let go.
function M.confirm_rows(f: any): { Row }
    return {
        { text = string.format("RELEASE %s, %s?", name_of(f), Fish.weight_text(f)), enabled = false, kind = "title" },
        { text = "YES", kind = "yes" },
        { text = "NO", kind = "no" },
    }
end

return M
