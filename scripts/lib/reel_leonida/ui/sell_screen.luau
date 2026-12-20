-- reel_leonida/ui/sell_screen: the rows of the list a buyer shows.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- Words only, no game calls. The rows go to the game's small list menu (game/ui), which
-- takes at most 12 rows: SELL ALL, up to ten fish, and LEAVE. What the buyer wants today
-- is not said here: it is on the map, on the buyer's point (M.map_name).
--
-- The game keeps every different row text for the whole session (VISE allows 64 KiB), so
-- fish rows carry whole pounds, rounded down as the game's own catch card does.

local Species = require("reel_leonida/data/species")

local M = {}

export type Row = {
    text: string,
    enabled: boolean?,
    kind: string,            -- "all", "fish", "leave"
    index: number?,          -- the fish's place in the cooler, for "fish" rows
}

M.FISH_ROWS = 10

local function name_of(f: any): string
    local s = Species.by_model[f.species]
    return if s then s.name else "Fish"
end

-- The name of a buyer's point on the map. `demand` = { salt = "HIGH", fresh = "HIGHEST" }
-- (economy/market demand words; HIGHEST where this buyer is the day's top buyer).
function M.map_name(name: string, demand: { salt: string, fresh: string }): string
    return string.format("%s · Saltwater %s · Freshwater %s", name, demand.salt, demand.fresh)
end

function M.rows(quote: any): { Row }
    local rows: { Row } = {
        { text = string.format("SELL ALL · $%d", quote.total), enabled = #quote.lines > 0, kind = "all" },
    }
    for i = 1, math.min(#quote.lines, M.FISH_ROWS) do
        local line = quote.lines[i]
        table.insert(rows, {
            text = string.format("%s · %d LB · $%d", name_of(line.fish), line.fish.oz // 16, line.price),
            kind = "fish", index = line.index,
        })
    end
    table.insert(rows, { text = "LEAVE", kind = "leave" })
    return rows
end

return M
