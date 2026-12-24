-- reel_leonida/ui/buyer_card: the words on a fish buyer's map card.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- The game draws a card for a bar when the big map's pointer is on it: a title and a
-- description, both ordinary text labels. The mod overrides those two labels so the card
-- reads like a stolen-goods buyer's: a "fish to sell" line, the place's sentence, then a
-- row per water with what the catch would fetch there and the buyer's demand level, and
-- the catch total. Layout found in game on the Rusty Anchor's card, 2026-12-20
-- (research/dealer-card): the fields take Scaleform's HTML-like tags.
--   * The title field prints in capitals; ~case_lower~ ... ~case_end~ runs give lower case.
--   * Right-aligned values: one <textformat tabstops> around all rows, a tab stop per
--     value at (right edge - the value's width); N tabs reach the Nth stop.
--   * A thin divider: an underlined run of tabs on a small line.
--   * A label holds at most 511 bytes (VISE); build() keeps to it.
-- Pure: no game calls.

local M = {}

M.MAX_BYTES = 511
local RIGHT = 957          -- px from the text's left edge to where values end
local LINE_END = 960       -- the divider's last stop
-- Widths at size 46 in the card's condensed bold face. Worked out from three stops that
-- lined up in game ("$310 HIGHEST" 742, "LOW" 898, "$310" 890, "HIGHEST" alone 831); the rest are estimates.
local WORD_W: { [string]: number } = { LOW = 59, MEDIUM = 116, HIGH = 70, HIGHEST = 126 }
local DIGIT_W, COMMA_W, SPACE_W, LETTER_W = 16.8, 8, 22, 19.7

local GREEN = "#6ECB63"
local ICON = "~BLIP_STYLE_ACTIVITY_FISHING~ "
local DOLLAR, DOLLAR_GREY = "~BLIP_STYLE_TOOLTIP_CASH_DOLLAR~", "~BLIP_STYLE_TOOLTIP_CASH_DOLLAR_UNAVAILABLE~"
local DIVIDER_A, DIVIDER_B = [[<font size="10" color="#999999"><u>]], [[</u></font><br>]]

export type Water = { level: string, amount: number }
-- `spoiled`: the player has fish with them and this buyer turns some down for being spoiled.
export type Input = { name: string, sentence: string, salt: Water, fresh: Water, spoiled: boolean? }

-- 1234567 -> "$1,234,567"
function M.money(n: number): string
    local s = tostring(math.max(0, math.floor(n + 0.5)))
    local out = ""
    while #s > 3 do
        out = "," .. string.sub(s, -3) .. out
        s = string.sub(s, 1, -4)
    end
    return "$" .. s .. out
end

function M.width(text: string): number
    local w = 0
    for word in string.gmatch(text, "%S+") do
        if w > 0 then w += SPACE_W end
        if WORD_W[word] then
            w += WORD_W[word]
        else
            for ch in string.gmatch(word, ".") do
                w += if ch == "," then COMMA_W elseif string.match(ch, "[%d%$]") then DIGIT_W else LETTER_W
            end
        end
    end
    return w
end

-- Sentence case for the title field: capitals stay as written, everything else goes into
-- lower-case runs. Tags (<b>, </b>) pass through inside a run.
function M.sentence(text: string): string
    local out, run = "", ""
    local function flush()
        if run ~= "" then out ..= "~case_lower~" .. run .. "~case_end~" end
        run = ""
    end
    local i = 1
    while i <= #text do
        local ch = string.sub(text, i, i)
        if ch == "<" then
            local j = string.find(text, ">", i, true) or #text
            run ..= string.sub(text, i, j)
            i = j
        elseif string.match(ch, "%u") and (i == 1 or string.match(string.sub(text, i - 1, i - 1), "[%s>]")) then
            -- a capital that starts a word; the space before it stays inside the run
            flush()
            out ..= ch
        else
            run ..= string.upper(ch)
        end
        i += 1
    end
    flush()
    return out
end

local function title(input: Input, any: boolean): string
    local head = if any then DOLLAR .. " " .. M.sentence("Fish to sell") else DOLLAR_GREY .. " " .. M.sentence(if input.spoiled then "Won't buy spoiled fish" else "No fish to sell")
    return [[<textformat leading="14">]] .. string.upper(input.name) .. [[<br><font face="robin_pro_regular" size="46">]]
        .. head .. "<br>" .. M.sentence(input.sentence) .. "</font></textformat>"
end

local function desc(input: Input, icons: boolean, colour: boolean): string
    local total = input.salt.amount + input.fresh.amount
    -- label, the value's plain text (for its width), the value's markup
    local rows: { { string } } = {}
    for _, r in { { "SALTWATER", input.salt }, { "FRESHWATER", input.fresh } } :: { { any } } do
        local w: Water = r[2]
        local plain, mark = w.level, w.level
        if w.amount > 0 then
            local m = M.money(w.amount)
            plain = m .. " " .. w.level
            mark = (if colour then [[<font color="]] .. GREEN .. [[">]] .. m .. "</font>" else m) .. " " .. w.level
        end
        table.insert(rows, { (if icons then ICON else "") .. r[1], plain, mark })
    end
    if total > 0 then table.insert(rows, { "CATCH TOTAL", M.money(total), M.money(total) }) end
    -- distinct stops, ascending, the divider's last
    local stops: { number } = { LINE_END }
    local at: { number } = {}
    for i, r in rows do
        at[i] = math.floor(RIGHT - M.width(r[2]) + 0.5)
        if not table.find(stops, at[i]) then table.insert(stops, at[i]) end
    end
    table.sort(stops)
    local strs = {}
    for _, s in stops do table.insert(strs, tostring(s)) end
    local divider = DIVIDER_A .. string.rep("&#9;", #stops) .. DIVIDER_B
    local body = ""
    for i, r in rows do
        if i > 1 then body ..= divider end
        body ..= r[1] .. string.rep("&#9;", table.find(stops, at[i]) :: number) .. r[3]
        if i < #rows then body ..= "<br>" end
    end
    return [[<font face="gta_art_deco_condensed_bold" size="46"><textformat tabstops="[]] .. table.concat(strs, ",")
        .. [[]"><font size="16">&#9;</font><br>]] .. body .. "</textformat></font>"
end

-- The two labels. Each is at most MAX_BYTES; a description that would run over loses its
-- colour, then its icons.
function M.build(input: Input): (string, string)
    local any = input.salt.amount + input.fresh.amount > 0
    local d = desc(input, true, true)
    if #d > M.MAX_BYTES then d = desc(input, true, false) end
    if #d > M.MAX_BYTES then d = desc(input, false, false) end
    return title(input, any), d
end

return M
