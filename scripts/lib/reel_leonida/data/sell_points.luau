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
    -- More people who buy for the same place (a second bartender, a second branch). They
    -- share the place's id, so its demand levels and prices are one and the same.
    also: { Staff }?,
    -- A place on its own water always starts the day at HIGHEST for it.
    home_water: ("salt" | "fresh")?,
    -- The place's own map card: the text labels of its name and of its description (the
    -- mod puts the buyer card's words in them), and the sentence under the title.
    card: { names: { number }, desc: number, sentence: string }?,
    -- The place's own map icon: the keys the game may keep it under (a place's key is the
    -- text key of its name) and the icon's own style, which it goes back to. Without it the
    -- place is not marked on the map when it would buy.
    icon: { keys: { number }, style: number }?,
}
export type Staff = { x: number, y: number, z: number, staff_model: string }

local M = {}

M.list = {
    { id = "chucks", kind = "bait_shop", name = "Chuck's Tackle & Shot",
        x = -2144.89, y = -5538.42, z = 5.02, buyer_mod = 0.7,
        staff_model = "0X76B312E007E2F9A3", -- vise-validate: model-hash
        icon = { keys = { 0xBDCB784E }, style = 0x4D195BB9 } },   -- style: BLIP_STYLE_STORE_GUN, unseen
    { id = "rusty_anchor", kind = "restaurant", name = "The Rusty Anchor",
        x = -2258.32, y = -5268.49, z = 3.90, buyer_mod = 0.9,
        staff_model = "0X3294430CA07D09DF", -- vise-validate: model-hash
        card = { names = { 0x4D228969, 0x0072BE39, 0x2D9B0995, 0x5D131C7C, 0xD9741E98, 0x5EB74940 }, desc = 0xA5032528,
            sentence = "The Rusty Anchor will buy <b>fish</b> at their bar." },
        icon = { keys = { 0x4D228969, 0x0072BE39, 0x2D9B0995, 0x5D131C7C, 0xD9741E98 }, style = 0x69A671F1 } },   -- BLIP_STYLE_ACTIVITY_RUSTY
    -- On Lake Leonida: freshwater is its home water. Two people work the bar (read in game
    -- on 2026-12-20); either one buys.
    { id = "anakala_sams", kind = "restaurant", name = "Anakala Sam's",
        x = -2445.72, y = 4224.28, z = 23.59, buyer_mod = 0.9,
        staff_model = "0X02B0B23DA28F4F6B", -- vise-validate: model-hash
        also = { { x = -2446.99, y = 4215.48, z = 23.59,
            staff_model = "0X8B7E5342261BC610" } }, -- vise-validate: model-hash
        home_water = "fresh",
        card = { names = { 0xBB32540E }, desc = 0xB3A14786,
            sentence = "Anakala Sam's will buy <b>fish</b> at their bar." },
        icon = { keys = { 0xBB32540E }, style = 0x39BF93AB } },   -- style: BLIP_STYLE_STORE_BAR, unseen
    -- Two bartenders, read in game on 2026-12-20. No map card yet (its text labels are unread).
    { id = "la_medusa", kind = "restaurant", name = "La Medusa",
        x = -3307.56, y = -6591.09, z = 3.03, buyer_mod = 0.9,
        staff_model = "0XB8765C7261FD163C", -- vise-validate: model-hash
        also = { { x = -3315.58, y = -6594.72, z = 3.09,
            staff_model = "0X8C6841A3A768B1A7" } }, -- vise-validate: model-hash
        icon = { keys = { 0xA3A6E7C7 }, style = 0x39BF93AB } },   -- style: BLIP_STYLE_STORE_BAR, unseen
    -- Same two bartender models as La Medusa (read in game on 2026-12-20): they are roles.
    -- Its place key is not known, so it is not marked on the map.
    { id = "cheeky_mutineer", kind = "restaurant", name = "The Cheeky Mutineer",
        x = -2531.45, y = -5715.72, z = 3.07, buyer_mod = 0.9,
        staff_model = "0XB8765C7261FD163C", -- vise-validate: model-hash
        also = { { x = -2529.17, y = -5715.30, z = 3.10,
            staff_model = "0X8C6841A3A768B1A7" } } }, -- vise-validate: model-hash
} :: { Point }

M.STAFF_REACH = 15   -- metres from the spot within which a person of the model is the buyer

-- Every person who buys for `p`: the place's own spot first, then its `also` list.
function M.staff(p: Point): { Staff }
    local out: { Staff } = { { x = p.x, y = p.y, z = p.z, staff_model = p.staff_model } }
    for _, s in p.also or {} do table.insert(out, s) end
    return out
end

-- Buyer id -> home water, for the market.
function M.home_waters(): { [string]: string }
    local out = {}
    for _, p in M.list do
        if p.home_water then out[p.id] = p.home_water end
    end
    return out
end

function M.ids(): { string }
    local ids = {}
    for _, p in M.list do table.insert(ids, p.id) end
    return ids
end

return M
