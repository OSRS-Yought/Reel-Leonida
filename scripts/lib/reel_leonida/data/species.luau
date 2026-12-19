-- reel_leonida/data/species: fish species the mod knows.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- Keyed by the fish's model ID as VISE reports it ("0x" + 16 upper-case hex digits).
-- Model IDs are from our own catches (research/phase0/README.md, research/fish-tap/README.md).
--
-- PLACEHOLDER WEIGHTS. min_lb and max_lb are Claude's guesses, set so the handful of
-- weights seen in Phase 0 fall inside them. They are NOT the game's real per-species
-- ranges and are only used when the fish-tap plugin is not running. Replace them with
-- ranges derived from the plugin's exact weights once enough catches are logged.

export type Species = { name: string, model: string, min_lb: number, max_lb: number }

local list: { Species } = {
    { name = "Spanish mackerel",     model = "crf_mackerel_spanishatlantic_m_00", min_lb = 1.0, max_lb = 8.0 },
    { name = "Littlehead porgy",     model = "crf_porgy_littlehead_m_00",         min_lb = 0.3, max_lb = 2.0 },
    { name = "Stoplight parrotfish", model = "crf_parrotfish_stoplight_m_00",     min_lb = 0.5, max_lb = 3.5 },
    { name = "Northern red snapper", model = "crf_snapper_rednorthern_m_00",      min_lb = 2.0, max_lb = 12.0 },
    { name = "Permit",               model = "crf_permit_generic_m_00",           min_lb = 6.0, max_lb = 30.0 },
    { name = "Cobia",                model = "crf_cobia_generic_m_00",            min_lb = 8.0, max_lb = 45.0 },
    { name = "Atlantic tarpon",      model = "crf_tarpon_atlantic_m_00",          min_lb = 8.0, max_lb = 60.0 },
    -- Caught 2026-12-18; the model ID is from the log, the model name is a guess from the pattern.
    { name = "Yellowtail snapper",   model = "crf_snapper_yellowtail_m_00",       min_lb = 0.5, max_lb = 5.0 },
}

local ids: { [string]: string } = {
    crf_mackerel_spanishatlantic_m_00 = "0xC70D3751ADB2F360", -- vise-validate: model-hash
    crf_porgy_littlehead_m_00 = "0x4B600D7CC43F914B", -- vise-validate: model-hash
    crf_parrotfish_stoplight_m_00 = "0x55583DCC6F7F4F4D", -- vise-validate: model-hash
    crf_snapper_rednorthern_m_00 = "0x150551C453EA7AF1", -- vise-validate: model-hash
    crf_permit_generic_m_00 = "0x8D8BB9C60CC63D76", -- vise-validate: model-hash
    crf_cobia_generic_m_00 = "0x14DD6EE78894DBED", -- vise-validate: model-hash
    crf_tarpon_atlantic_m_00 = "0x00A7CA802D95CF65", -- vise-validate: model-hash
    crf_snapper_yellowtail_m_00 = "0x16F688DD327AB1AF", -- vise-validate: model-hash
}

local by_id: { [string]: Species } = {}
for _, s in list do by_id[ids[s.model]] = s end

return { by_id = by_id, list = list }
