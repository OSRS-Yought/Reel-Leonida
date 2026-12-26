-- reel_leonida/ui/catch_card: the words shown while a caught fish is in hand.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- Words only, no game calls. `view` is catch/flow's View.

local Fish = require("reel_leonida/inventory/fish")
local Species = require("reel_leonida/data/species")

local M = {}

local function cooler_text(cooler: any): string
    return string.format("Cooler %d/%d", cooler:count(), cooler.capacity)
end

local function weight_text(w: any): string
    local text = Fish.oz_text(w.weight_oz)
    return if w.source == "game" then text else "≈ " .. text
end

-- Title, body and the prompt's words (nil for no prompt). `est_price` is what the fish
-- would fetch at the fish market today, or nil when that is not known.
function M.text(view: any, cooler: any, est_price: number?): (string, string, string?)
    if not view.known then
        return "UNKNOWN FISH", "Reel Leonida doesn't know this one yet.", nil
    end
    local title = string.upper(view.species_name)
    local w = view.weight
    if w == nil then return title, "Weighing…", nil end
    if view.reason == "full" then
        return title, weight_text(w) .. " · " .. cooler_text(cooler), "COOLER FULL"
    end
    local parts = { weight_text(w) }
    if est_price then table.insert(parts, string.format("about $%d", est_price)) end
    table.insert(parts, cooler_text(cooler))
    return title, table.concat(parts, " · "), if view.can_keep then "KEEP" else nil
end

-- What to say once a fish is in the cooler. `cooler` already holds it.
function M.kept(fish: any, cooler: any): (string, string)
    local s = Species.by_model[fish.species]
    local name = if s then s.name else "Fish"
    return "KEPT", string.format("%s, %s · %s", name, Fish.weight_text(fish), cooler_text(cooler))
end

return M
