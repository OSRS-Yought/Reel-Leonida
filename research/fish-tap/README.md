# fish-tap: first game test (2026-12-18)

*Run by Claude with Yought playing. Game build 1.0.2.1 on VODKA, VISE 0.9.0, fish-tap 0.1.0 with `reel_leonida_tap_check.luau`.*

## Result

The plugin read the game's `STATS::_STAT_FISH_CAUGHT` call for every catch. Claude predicted the card weights from the log before seeing them.

| Species | Model ID | Plugin weight (lb) | × 16 (oz) | Catch card |
|---|---|---|---|---|
| Cobia | `0x14DD6EE78894DBED` | 14.6756258 | 234.81 | 14 lb 10 oz |
| Atlantic tarpon | `0x00A7CA802D95CF65` | 13.9763126 | 223.62 | 13 lb 15 oz |
| Permit | `0x8D8BB9C60CC63D76` | 16.6986198 | 267.18 | 16 lb 11 oz |

- **The card truncates to whole ounces.** Rounding to nearest would give 14 lb 11 oz and 14 lb 0 oz for the first two.
- **Argument cells** are handle lo, handle hi, size class, weight, as assumed. The upper half of cells 2 and 3 held `0x00000002`; only the low 32 bits are the value.
- **The handle matches** the held fish's handle, so a weight can be tied to the right fish.
- **The call comes first.** Each `CAUGHT` line is logged before the fish is in hand.
- **Size class** was `0x145128D1` for all three (cobia, tarpon, permit).
- **FPS:** about 40 with the rod away and the same with the rod out.

## New species

Atlantic tarpon is `crf_tarpon_atlantic_m_00` (MurmurHash3 x64-128, low 64 bits, of the name gives `0x00A7CA802D95CF65`).

## `_STAT_FISH_WEIGHED`

Fired once, when a hooked fish escaped, with no `CAUGHT` call: `u32_0 = 0x15E797B3`, cell 1 = `0x145128D1` (the same size-class hash), `f32_2 = 16.584` lb. So the game knows a fish's weight while it is still on the line. One sample only.

## A carried ped is not always a fish

Early in the session, before any fishing, the scripts saw the player carrying a ped (model `0x6711F5ABD530E273`, physics mass 97, 41 bones) with no hook-up and no catch call. The player had not caught or held a fish. The model is not a `crf_*` fish and matches no name in the public ped list. So "the player is carrying a ped" does not mean "the player is holding a fish". A keep prompt must check for a catch record from the plugin, or a known fish model, first.

## Open

- What that carried ped was.
- Long-session stability. No stutters or crashes in this session.
