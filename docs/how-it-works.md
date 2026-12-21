# How Reel Leonida works

Reel Leonida is a fishing overhaul for GTA VI story mode. It runs on VISE (script host) under the
VODKA runner, on game build 1.0.2.1. This page describes the mod as it is built today (0.1,
"Keep & Sell", still in development) and where it is going.

## The idea

The base game's fishing is good, but outside one mission every catch goes back in the water.
Reel Leonida lets you keep what you catch, carry it, store it, and sell it, and builds a fishing
career on top of that.

Two rules shape every feature:

- **It has to look like the game made it.** Fish are carried with the game's own animal carries,
  prompts are the game's prompts, lists are the game's lists, buyers are people who already stand
  in the world. The mod draws no text of its own except for a fatal error (a missing plugin, a save
  it cannot read).
- **It has to fit the GTA universe.** Names, brands, buyers and mechanics stay in-universe. Where
  the game has no brand or example to use, the mod makes a believable parody the way the series
  does.

## What 0.1 does

**Keep.** After a catch the game shows its catch card. A KEEP prompt appears next to the game's own
release prompt. Kept fish become a real carried animal in your hand. The hold depends on the fish:
small fish hang from one hand, thick fish go under the arm, large fish are carried in front, eels
are draped. The weight is the game's own number for that fish, read by the `fish-tap` plugin.

**Cooler.** A physical cooler you carry one-handed, set down, and load into a vehicle: a trunk, a
truck bed (from behind or over the side), a back seat, or a boat's deck. It holds 12 fish. One
prompt on the cooler opens its list (tap) or picks it up (hold). Storing and taking a fish out play
the game's own motions. After a restart of the game the cooler is in your own vehicle, the way the
game returns long guns to the trunk.

**Trunk.** Without a cooler, a fish goes into a vehicle's storage with the game's own STOW line and
shows in the game's own STORAGE list under its own name and grade, for example "Snook (Fresh)", next
to anything else in there. Capacity is the vehicle's own.

**Sell.** Bartenders and shop clerks who would plausibly buy fish get a SELL FISH line in the
game's interaction menu. Each buyer has a demand level for saltwater and for freshwater fish (LOW,
MEDIUM, HIGH, HIGHEST) that changes by the day and drops as you sell to them. The level shown on
the buyer's map card is exactly what sets the price. The buyer paying best for what you carry gets
an icon on the minimap.

**Throwing a fish back.** A fish thrown into water is released. A fish left on the ground is gone
once you leave it behind.

## How it is put together

```
scripts/reel_leonida.luau         entry script: wires the modules, owns the live state
scripts/lib/reel_leonida/
  catch/       reading a catch and its weight; the keep flow
  inventory/   a fish record; the cooler's contents
  economy/     price of one fish; buyer demand; selling
  persist/     the save (text, versioned) and where it is kept
  game/        everything that calls the game: carry, cooler object, vehicles, prompts, buyers
  ui/          the words on prompts, lists and cards (no game calls)
  data/        species, carries, buyers, tuning numbers
plugins/fish-tap/                 reads the game's own weight for a caught fish
plugins/fish-carry/               gives fish a carry, and items the game's storage can list
tests/luau/                       tests that run outside the game
research/                         what was found out about the game, with the scripts used
```

Modules outside `game/` make no game calls, so prices, demand, the save format and the keep flow
are tested without the game (`python3 tests/luau/run.py`).

**Why two native plugins.** Scripts cannot do two things the mod needs. `fish-tap` listens for the
call the game makes when it records a catch, which carries the exact weight shown on the catch
card. `fish-carry` answers the game's lookup "how is this animal carried" for fish, which the game
has no answer for, and adds the item, name and loot entries that make a stowed fish a real entry in
vehicle storage. Both only add entries or read values; neither changes game files on disk, and
everything they add is taken out again when the plugin stops.

**The save.** A small text block (cooler contents and place, buyer demand, catch tally) stored in
the story save, with VISE's own storage as fallback. Lines a version does not know are kept and written
back. A save from a newer version is left untouched.

## Safety rules

- Story mode only. Nothing here touches online play.
- No game file on disk is changed.
- A native call is only made with a signature that was verified on this game build. A call that
  fails is switched off for the session instead of being retried.
- The mod stays out of the way during missions.
- Every compiled file in a release is built from this repository.

## Where it is going

| Release | Theme |
|---|---|
| 0.1 | Keep & Sell: everything above |
| 0.2 | Polish: freshness (Fresh, Good, Spoiled), both playable characters, more buyers |
| 0.3 | Storage and progression: boat storage, unlocks that follow the story's chapters |
| 0.4 | Chum, a phone app: catch log, buyers, forecasts |
| 0.5 | Forecasts and the species backbone: where fish are, by water, time and weather |
| 0.6 | Career: gear worth earning, bounties from buyers, tournaments |

The order can change as the game's internals allow.

## Builds on

- [VISE](https://github.com/letilav0/VISE) by letilav0 (MIT): the script and plugin host.
- [Leonida Fishing Club](https://github.com/MrCloudy2/leonida-fishing-club) by MrCloudy2 (MIT): public
  research on the weight formula, used when the game's own weight cannot be read. Its notice is kept
  in `NOTICE.md`.
- [DurtyFree's GTA VI data dumps](https://github.com/DurtyFree/gta-vi-data-dumps): the game's model
  list, from which the species table's model ids are derived.
