-- reel_leonida/ui/sell_screen: the rows of the list a buyer shows.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- Words only, no game calls. The rows go to the game's small list menu (game/ui), which
-- takes at most 12 rows and has no title, so the first row says what the buyer wants
-- today and cannot be picked. Then SELL ALL, up to nine fish, and LEAVE.
--
-- The game keeps every different row text for the whole session (VISE allows 64 KiB), so
-- fish rows carry whole pounds, rounded down as the game's own catch card does.

local Species = require("reel_leonida/data/species")

local M = {}

export type Row = {
    text: string,
    enabled: boolean?,
    kind: string,            -- "demand", "all", "fish", "leave"
    index: number?,          -- the fish's place in the cooler, for "fish" rows
}

M.FISH_ROWS = 9

local function name_of(f: any): string
    local s = Species.by_model[f.species]
    return if s then s.name else "Fish"
end

-- `demand` = { salt = "HIGH", fresh = "HIGHEST" } (economy/market demand words; HIGHEST
-- where this buyer is the day's top buyer).
function M.rows(quote: any, demand: { salt: string, fresh: string }): { Row }
    local rows: { Row } = {
        { text = string.format("SALTWATER %s · FRESHWATER %s", demand.salt, demand.fresh), enabled = false, kind = "demand" },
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
