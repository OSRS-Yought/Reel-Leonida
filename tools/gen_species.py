#!/usr/bin/env python3
"""Writes scripts/lib/reel_leonida/data/species.luau from a list of the game's model names.

Usage: python3 tools/gen_species.py <peds.json>

<peds.json> is a local copy of the ped list from DurtyFree's gta-vi-data-dumps
(https://github.com/DurtyFree/gta-vi-data-dumps). It is read for model NAMES only and is
never committed here. Everything else in the output is ours:

  - the model ID is computed from the name (low 64 bits of MurmurHash3 x64-128, seed 0, of
    the lower-case name), which is how the game derives it;
  - display names, water (salt or fresh), weight ranges and prices are the hand-kept
    tables below. Ranges and prices are placeholders to balance in play, not game data.
"""
import json
import pathlib
import sys

MASK = (1 << 64) - 1


def _rotl(x, r):
    return ((x << r) | (x >> (64 - r))) & MASK


def _fmix(k):
    k ^= k >> 33
    k = (k * 0xFF51AFD7ED558CCD) & MASK
    k ^= k >> 33
    k = (k * 0xC4CEB9FE1A85EC53) & MASK
    k ^= k >> 33
    return k


def murmur3_x64_128_low(data: bytes, seed: int = 0) -> int:
    """The first (low) 64-bit half of MurmurHash3 x64-128."""
    c1, c2 = 0x87C37B91114253D5, 0x4CF5AD432745937F
    h1 = h2 = seed
    blocks = len(data) // 16
    for i in range(blocks):
        k1 = int.from_bytes(data[16 * i:16 * i + 8], "little")
        k2 = int.from_bytes(data[16 * i + 8:16 * i + 16], "little")
        k1 = (k1 * c1) & MASK; k1 = _rotl(k1, 31); k1 = (k1 * c2) & MASK; h1 ^= k1
        h1 = _rotl(h1, 27); h1 = (h1 + h2) & MASK; h1 = (h1 * 5 + 0x52DCE729) & MASK
        k2 = (k2 * c2) & MASK; k2 = _rotl(k2, 33); k2 = (k2 * c1) & MASK; h2 ^= k2
        h2 = _rotl(h2, 31); h2 = (h2 + h1) & MASK; h2 = (h2 * 5 + 0x38495AB5) & MASK
    tail = data[16 * blocks:]
    if len(tail) > 8:
        k2 = int.from_bytes(tail[8:], "little")
        k2 = (k2 * c2) & MASK; k2 = _rotl(k2, 33); k2 = (k2 * c1) & MASK; h2 ^= k2
    if tail:
        k1 = int.from_bytes(tail[:8], "little")
        k1 = (k1 * c1) & MASK; k1 = _rotl(k1, 31); k1 = (k1 * c2) & MASK; h1 ^= k1
    h1 ^= len(data); h2 ^= len(data)
    h1 = (h1 + h2) & MASK; h2 = (h2 + h1) & MASK
    h1 = _fmix(h1); h2 = _fmix(h2)
    h1 = (h1 + h2) & MASK
    return h1


def model_id(name: str) -> str:
    return "0x%016X" % murmur3_x64_128_low(name.lower().encode("ascii"))


# crf_* models that are not fish you land.
NOT_FISH = {
    "crf_mermaid_formaldehyde_f_00",
    "crf_jellyfish_manowar_m_00",
    "crf_jellyfish_moon_m_00",
}

# Freshwater models, by our reading of the names. Everything else is saltwater.
FRESH = {
    "crf_bass_largemouth_m_00", "crf_bluegill_generic_m_00", "crf_carp_koi_m_00",
    "crf_catfish_channel_m_00", "crf_chubsucker_lake_m_00", "crf_eel_american_m_00",
    "crf_frankenfish_standard_m_00", "crf_gar_florida_m_00", "crf_pickeral_redfin_m_00",
    "crf_sunfish_redbreast_m_00",
}

# Species we have caught: display name as the game's catch card writes it (in our
# capitalisation), our placeholder range in lb, our placeholder price per lb.
# IDs seen in game, checked against the computed ones below.
CAUGHT = {
    "crf_mackerel_spanishatlantic_m_00": ("Atlantic Spanish mackerel", 1.0, 8.0, 9, "0xC70D3751ADB2F360"),
    "crf_porgy_littlehead_m_00": ("Littlehead porgy", 0.3, 2.0, 6, "0x4B600D7CC43F914B"),
    "crf_parrotfish_stoplight_m_00": ("Stoplight parrotfish", 0.5, 3.5, 8, "0x55583DCC6F7F4F4D"),
    "crf_snapper_rednorthern_m_00": ("Northern red snapper", 2.0, 12.0, 14, "0x150551C453EA7AF1"),
    "crf_permit_generic_m_00": ("Permit", 6.0, 30.0, 12, "0x8D8BB9C60CC63D76"),
    "crf_cobia_generic_m_00": ("Cobia", 8.0, 45.0, 11, "0x14DD6EE78894DBED"),
    "crf_tarpon_atlantic_m_00": ("Atlantic tarpon", 8.0, 60.0, 10, "0x00A7CA802D95CF65"),
    "crf_snapper_yellowtail_m_00": ("Yellowtail snapper", 0.5, 5.0, 10, "0x16F688DD327AB1AF"),
}

# Display names for species not caught yet, where the model name does not split cleanly.
# Unverified until the game's card is seen.
NAMES = {
    "crf_barracuda_great_m_00": "Great barracuda",
    "crf_bass_searock_m_00": "Rock sea bass",
    "crf_damselfish_yellowtail_m_00": "Yellowtail damselfish",
    "crf_dolphinfish_common_m_00": "Common dolphinfish",
    "crf_eel_moraygreen_m_00": "Green moray eel",
    "crf_eel_morayspotted_m_00": "Spotted moray eel",
    "crf_fish_salt_m_00": "Saltwater fish",
    "crf_fish_sugar_m_00": "Sugar fish",
    "crf_frankenfish_standard_m_00": "Frankenfish",
    "crf_grouper_goliathatlantic_m_00": "Atlantic goliath grouper",
    "crf_herring_threadatlantic_m_00": "Atlantic thread herring",
    "crf_jack_ambergreater_m_00": "Greater amberjack",
    "crf_pickeral_redfin_m_00": "Redfin pickerel",
    "crf_ray_eaglespotted_m_00": "Spotted eagle ray",
    "crf_ray_mantaoceanicgiant_m_00": "Giant oceanic manta ray",
    "crf_shark_hammerheadgreat_m_00": "Great hammerhead shark",
    "crf_swordfish_atlanticnorth_m_00": "North Atlantic swordfish",
    "crf_tuna_bluefinatlantic_m_00": "Atlantic bluefin tuna",
}
DROP_WORDS = {"generic", "common", "standard"}


def derived_name(model: str) -> str:
    if model in NAMES:
        return NAMES[model]
    parts = model.split("_")            # crf, kind, qualifier, sex, number
    kind, qualifier = parts[1], parts[2]
    words = [kind] if qualifier in DROP_WORDS else [qualifier, kind]
    return " ".join(words).capitalize()


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    peds = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
    models = sorted({(p.get("Name") or "").lower() for p in peds
                     if (p.get("Name") or "").lower().startswith("crf_")} - NOT_FISH)
    missing = sorted(set(CAUGHT) - set(models))
    if missing:
        print("caught species missing from the list: " + ", ".join(missing))
        return 1

    rows = []
    for model in models:
        mid = model_id(model)
        water = "fresh" if model in FRESH else "salt"
        if model in CAUGHT:
            name, low, high, price, seen = CAUGHT[model]
            if seen != mid:
                print(f"ID mismatch for {model}: computed {mid}, seen in game {seen}")
                return 1
            rows.append(f'    {{ name = "{name}", model = "{model}", id = "{mid}", water = "{water}", '
                        f'min_lb = {low}, max_lb = {high}, price_per_lb = {price} }}, -- vise-validate: model-hash')
        else:
            rows.append(f'    {{ name = "{derived_name(model)}", model = "{model}", id = "{mid}", water = "{water}" }}, '
                        f'-- vise-validate: model-hash; name unverified, water unverified')

    out = pathlib.Path(__file__).resolve().parents[1] / "scripts/lib/reel_leonida/data/species.luau"
    out.write_text(HEADER + "\n".join(rows) + FOOTER, encoding="utf-8", newline="\n")
    print(f"wrote {len(rows)} species ({len(CAUGHT)} caught) to {out}")
    return 0


HEADER = '''-- reel_leonida/data/species: fish species the mod knows.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- GENERATED by tools/gen_species.py. Do not edit by hand: change the tables in the tool.
--
-- `model` is the game's model name. `id` is the model ID as VISE reports it ("0x" + 16
-- upper-case hex digits), computed from the name; the caught species' IDs were also seen
-- in game (research/phase0, research/fish-tap, research/0.1-probe).
-- `water` is "salt" or "fresh".
--
-- PLACEHOLDERS. min_lb, max_lb and price_per_lb are Claude's guesses for the species we
-- have caught, set so the weights seen so far fall inside the range. They are not the
-- game's numbers. A species with no range gets no weight estimate, and one with no price
-- uses Tuning.DEFAULT_PRICE_PER_LB. Names and water marked unverified are read off the
-- model name and have not been seen on the game's catch card.

export type Species = {
    name: string, model: string, id: string, water: "salt" | "fresh",
    min_lb: number?, max_lb: number?, price_per_lb: number?,
}

local list: { Species } = {
'''

FOOTER = '''
}

local by_id: { [string]: Species } = {}
local by_model: { [string]: Species } = {}
for _, s in list do
    by_id[s.id] = s
    by_model[s.model] = s
end

return { by_id = by_id, by_model = by_model, list = list }
'''

if __name__ == "__main__":
    sys.exit(main())
