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
    kind: string,            -- "empty", "fish", "more", "carry"
    index: number?,          -- the fish's place in the cooler, for "fish" rows
}

local function name_of(f: any): string
    local s = Species.by_model[f.species]
    return if s then s.name else "Fish"
end

M.PAGE = 9   -- fish per page; the game's list takes 12 rows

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

-- Looking inside (the cooler's STORAGE prompt, on X): every fish with its weight and what
-- the fish market pays for it today. Picking a fish takes it out, into the hand (the entry
-- script does that). Picking the cooler up is its own prompt, on Y.
function M.rows(cooler: any, market: any, day: number, page: number?): { Row }
    local fish = cooler:list()
    if #fish == 0 then
        return {
            { text = "PICK UP COOLER", kind = "carry" },
            { text = "Empty. Catch something.", enabled = false, kind = "empty" },
        }
    end
    -- the first row (Yought, 2026-12-20), since the cooler has no line of its own for it
    local rows: { Row } = { { text = "PICK UP COOLER", kind = "carry" } }
    fish_rows(rows, fish, page or 1, function(f)
        local s = Species.by_model[f.species]
        local price = Price.quote(f, s, 1.0, market:reference(f.species, day))
        return string.format("%s · %s · $%d", name_of(f), Fish.weight_text(f), price)
    end)
    return rows
end

-- Fish lying loose in a vehicle (stowed through the game's own trunk storage, whose list
-- shows no row for a fish): name and weight. Picking one takes it in the hand.
M.LOOSE_MAX = 12   -- the game's list takes 12 rows

function M.loose_title(count: number): string
    return string.format("FISH (%d)", count)
end

function M.loose_rows(fish: { any }): { Row }
    local rows: { Row } = {}
    for i = 1, math.min(#fish, M.LOOSE_MAX) do
        table.insert(rows, { text = string.format("%s · %s", name_of(fish[i]), Fish.weight_text(fish[i])), kind = "fish", index = i })
    end
    return rows
end

return M
