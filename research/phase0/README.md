# Phase 0: catch-flow scouting (2026-12-18)

*Research run by Claude with Yought playing. Game build 1.0.2.1 on VODKA, VISE 0.9.0.*

`fishing_scout.luau` is a **read-only** VISE script. It changes nothing in the game and writes `[fishscout]` lines to `vise.log` when the state it watches changes. It was hot-reloaded several times during one session of shore fishing from a pier. The final version is the one in this folder.

## Catch flow

What the script saw, in order, for every catch:

1. **Rod in hand:** the held weapon entity is the rod (model `0x594426ED32AB3961`), and `OBJECT::_GET_FISHING_TACKLE_ENTITY` returns the lure on the line.
2. **Hooked:** `TASK::_GET_HOOKED_FISH_STATE` turns true. The tackle reports itself attached (`ENTITY::GET_ENTITY_ATTACHED_TO`) to the **fish**, which is a ped. This gives the fish's handle mid-fight.
3. **Landed and held:** `PED::_GET_FIRST_ENTITY_PED_IS_CARRYING` returns the fish (ped = true). This is the window for a keep prompt.
4. **Released:** the carry ends. The fish entity still exists about 1.5 m from the player.

The out-value of `_GET_HOOKED_FISH_STATE` stayed 0 throughout; only its return value changed.

## Species

The fish's model ID is the low 64 bits of MurmurHash3 x64-128 (seed 0) of its lowercased model name. Names come from DurtyFree's GTA VI data dumps (`peds.json`). Every species caught matched:

| Species (as shown in game) | Model name | Model ID |
|---|---|---|
| Spanish mackerel | `crf_mackerel_spanishatlantic_m_00` | `0xC70D3751ADB2F360` |
| Littlehead porgy | `crf_porgy_littlehead_m_00` | `0x4B600D7CC43F914B` |
| Stoplight parrotfish | `crf_parrotfish_stoplight_m_00` | `0x55583DCC6F7F4F4D` |
| Northern red snapper | `crf_snapper_rednorthern_m_00` | `0x150551C453EA7AF1` |
| Permit | `crf_permit_generic_m_00` | `0x8D8BB9C60CC63D76` |
| Cobia | `crf_cobia_generic_m_00` | `0x14DD6EE78894DBED` |

## Lures

| Lure | Tackle model ID |
|---|---|
| Small saltwater | `0x90199B638F00EACB` |
| Medium saltwater | `0xBCB496219FFA23DF` |
| Large saltwater | `0xF60339BB710DD614` |

## Weight

Weights shown on the game's catch card (noted by Yought): porgy 9 oz; parrotfish 1 lb 1 oz; snapper 5 lb 0 oz and 4 lb 5 oz; permit 16 lb 1 oz, 15 lb 12 oz and 14 lb 14 oz; cobia 13 lb 9 oz.

- **Physics mass is not weight.** `ENTITY::_GET_ENTITY_MASS` is a per-size-class constant: 1.5 for small fish, 10 for cobia, 100 for permit.
- **Head-to-tail bone span** sorted the three permits correctly (1.091 m, 1.034 m and 0.927 m in hand), but varied far more than weight would explain (18% vs 8%). Most of the variation is pose. A pose-independent bone-segment test was added at the end of the session but has no data yet.
- **Conclusion:** the reliable source is the game's own `STATS::_STAT_FISH_CAUGHT(fish, size class, weight lb)` call at each catch, which we'll read through VISE's native tracer.

## Notes

- `vise:ped_spawn` events did not fire for hooked fish.
- `PED::GET_PED_MONEY` returned nothing usable.
- Every native used here was called with the signature in the script. None crashed.
