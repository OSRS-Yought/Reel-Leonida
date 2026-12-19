-- reel_leonida/data/hold_pose: the game's own "dead fish in the hand" clip for a species.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- The game ships a clip dictionary per species for a fish held after unhooking, with a
-- dead variant: gameplay@sports@fishing@shore@unhook@<size>@<name>@idle_dead (names from
-- DurtyFree's gta-vi-data-dumps animDicts.json). Its clip is called "idle" (found in game
-- 2026-12-19 on the mackerel; assumed, not yet seen, for the others). The size word is the
-- game's own: fish_sml, fish_med, fish_lrg.
--
-- Which model goes with which dictionary is read off the names by Claude. Species with no
-- entry (sharks, rays, sailfish, swordfish, koi, damselfish, goliath grouper, frankenfish;
-- the tunas have no dead variant) get no pose and keep moving in the hand.

local M = {}

M.CLIP = "idle"

local BY_MODEL: { [string]: string } = {
    crf_barracuda_great_m_00 = "fish_lrg@barracuda",
    crf_bass_largemouth_m_00 = "fish_med@bass_lrg_mouth",
    crf_bass_searock_m_00 = "fish_sml@bass_searock",
    crf_bass_striped_m_00 = "fish_lrg@bass_striped",
    crf_bluegill_generic_m_00 = "fish_sml@bluegill",
    crf_catfish_channel_m_00 = "fish_med@catfish",
    crf_chubsucker_lake_m_00 = "fish_sml@chub",
    crf_cobia_generic_m_00 = "fish_lrg@cobia",
    crf_dolphinfish_common_m_00 = "fish_lrg@dolphinfish",
    crf_drum_black_m_00 = "fish_lrg@drum",
    crf_eel_american_m_00 = "fish_med@eel",
    crf_eel_moraygreen_m_00 = "fish_lrg@morayeel",
    crf_eel_morayspotted_m_00 = "fish_med@eel_spotted",
    crf_fish_salt_m_00 = "fish_med@salt_fish",
    crf_fish_sugar_m_00 = "fish_lrg@sugar_fish",
    crf_gar_florida_m_00 = "fish_lrg@gar",
    crf_grouper_black_m_00 = "fish_lrg@grouper_black",
    crf_grouper_tiger_m_00 = "fish_med@grouper_tiger",
    crf_grunt_bluestriped_m_00 = "fish_sml@grunt",
    crf_herring_threadatlantic_m_00 = "fish_sml@herring",
    crf_hogfish_generic_m_00 = "fish_lrg@hogfish",
    crf_jack_ambergreater_m_00 = "fish_lrg@amberjack",
    crf_lionfish_red_m_00 = "fish_med@lionfish",
    crf_mackerel_spanishatlantic_m_00 = "fish_med@mackerel",
    crf_parrotfish_stoplight_m_00 = "fish_med@parrotfish",
    crf_permit_generic_m_00 = "fish_lrg@permit",
    crf_pickeral_redfin_m_00 = "fish_sml@pickeral",
    crf_porgy_littlehead_m_00 = "fish_sml@porgy",
    crf_snapper_rednorthern_m_00 = "fish_med@snapper_red",
    crf_snapper_yellowtail_m_00 = "fish_med@snapper_yellow",
    crf_snook_common_m_00 = "fish_med@snook",
    crf_spadefish_atlantic_m_00 = "fish_med@spade_fish",
    crf_sunfish_redbreast_m_00 = "fish_sml@sunfish_redbreast",
    crf_tarpon_atlantic_m_00 = "fish_lrg@tarpon",
}

-- The clip dictionary for a species' model name, or nil.
function M.dict(model: string): string?
    local key = BY_MODEL[model]
    if not key then return nil end
    return "gameplay@sports@fishing@shore@unhook@" .. key .. "@idle_dead"
end

-- The game's size word for a species ("fish_sml", "fish_med", "fish_lrg"), or nil.
function M.size(model: string): string?
    local key = BY_MODEL[model]
    return if key then string.match(key, "^(fish_%a+)@") else nil
end

return M
