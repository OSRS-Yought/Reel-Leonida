-- reel_leonida/data/sell_points: who buys fish, and where they stand.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- 0.1 buyers are people the game already puts there ("staff"): a person of that model
-- within reach of the spot is the buyer, whatever they look like that day (the model is a
-- role: the clerk at Chuck's was a different man after a drive away and back, same model).
-- Models and spots were read in game on 2026-12-18 by facing each person.
--
-- buyer_mod is what the buyer pays against the full price. First guesses.

export type Point = {
    id: string, kind: string, name: string,
    x: number, y: number, z: number,
    buyer_mod: number,
    staff_model: string,   -- upper-case model ID text, as game/world.model gives it
}

local M = {}

M.list = {
    { id = "chucks", kind = "bait_shop", name = "Chuck's Tackle & Shot",
        x = -2144.89, y = -5538.42, z = 5.02, buyer_mod = 0.7,
        staff_model = "0X76B312E007E2F9A3" }, -- vise-validate: model-hash
    { id = "rusty_anchor", kind = "restaurant", name = "The Rusty Anchor",
        x = -2258.32, y = -5268.49, z = 3.90, buyer_mod = 0.9,
        staff_model = "0X3294430CA07D09DF" }, -- vise-validate: model-hash
} :: { Point }

M.STAFF_REACH = 15   -- metres from the spot within which a person of the model is the buyer

function M.ids(): { string }
    local ids = {}
    for _, p in M.list do table.insert(ids, p.id) end
    return ids
end

return M
