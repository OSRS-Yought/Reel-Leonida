# fish-carry

*Research plugin for Reel Leonida. Written by Claude (Anthropic) with Yought (OSRS-Yought). MIT.*

**Status: research build 0.0.1, not yet proven in game.** It is not part of any release.

`fish-carry.asi` lets the mod choose **how the game carries a dead fish**.

## Why

GTA VI gives every land animal, bird and reptile its own way of being picked up and carried (an iguana by the tail, an ibis by the neck, a pelican under the arm). It keeps that in a table: animal model → carry. 161 animals are in the table. **No fish is.** A dead fish that has been made carriable therefore falls through to the game's generic rule and is slung over the shoulder like a deer, whatever its size. How this was found is in [`research/carry-internals/README.md`](../../research/carry-internals/README.md).

The game reads that table through one small function (16 callers go through it). VISE has an official way for a plugin to put its own function in front of a game function ([hooks](https://github.com/letilav0/VISE/blob/main/docs/hooks.md)). fish-carry uses it: for the models a script names it answers "carry it like *this*", and every other question goes to the game untouched.

## What it does and does not do

- **Nothing until asked.** Loading the plugin changes nothing. The hook is only placed when a Luau script first sends `set`.
- **One hook, placed and removed by VISE.** VISE checks the function's first 16 bytes before it hooks, so on any other game build the hook is refused and the plugin turns itself off. VISE takes the hook out when the plugin stops.
- **It writes nothing into the game's data.** The game's own table is never changed.
- **It only answers for the animal table** (kind 1), and only with a carry the game has loaded: a config hash the game does not know is refused.
- **No files, no threads, no network, no game natives.** It imports only `KERNEL32.dll` and `msvcrt.dll`. The one memory read it makes (the list of loaded carry configs) goes through `ReadProcessMemory`, so a bad address is a refusal and not a crash.
- **GTA VI 1.0.2.1 only** (`game_scarlett_master.exe`, image size 184995840). Any other build: off.

The hook function runs on whatever game thread asks, outside VISE's fault guard. It is a dozen instructions: compare the kind, look the model up in a list of at most 64 rows, answer or pass on.

## Events

| Event | Direction | Payload |
|---|---|---|
| `reel_leonida.fish_carry.set` | script → plugin | text with two numbers: `"0x<model key> 0x<carry config>"`. Adds or changes a row. |
| `reel_leonida.fish_carry.clear` | script → plugin | `"0x<model key>"` forgets that row; anything else forgets every row. |
| `reel_leonida.fish_carry.query` | script → plugin | none. The plugin answers with `status`. |
| `reel_leonida.fish_carry.status` | plugin → script | `{ plugin, version, state, reason, rows, hits }`. Sent on load, after every `set` / `clear`, and on `query`. `hits` counts the questions the plugin has answered. |

| `state` | Meaning |
|---|---|
| `idle` | Loaded. Game untouched. |
| `ready` | Hook in place; rows are answered. |
| `waiting` | VISE could not place the hook this moment. Retried once a second, ten times. |
| `off` | Off until the game restarts. `reason`: `wrong_game_build`, `hook_refused` (no hook support, or the function's bytes differ) or `hook_busy`. |

A refused `set` leaves the state alone and gives the `reason`: `unknown_config`, `game_not_ready` (the carry data is not loaded yet) or `too_many_rows`.

## Install and remove

Copy `fish-carry.asi` into VISE's `plugins` folder; it loads at the next game start. Delete the file to remove it.

## Build it yourself

On Linux (or WSL), with `git`, `cmake`, `g++` and `g++-mingw-w64-x86-64-posix` installed:

```sh
plugins/fish-carry/build.sh
```

This fetches the VISE headers at the revision in [`VISE_PIN`](VISE_PIN), runs the tests, and writes `build/win64/fish-carry.asi` plus its SHA-256.

## Layout

| File | What it is |
|---|---|
| `src/carry.hpp` | All the behaviour. No Windows code, so the test can run it. |
| `src/main.cpp` | The VISE plugin wrapper: host and build check, events, the hook function. |
| `tests/carry_test.cpp` | Runs `carry.hpp` against a fake game: rows, refusals, hook retry, kind filter. |

## Open questions

- Does the game's pick-up really use this answer for a fish? (`_GET_CURRENT_OPTIMAL_CARRY_CONFIG` will show it at once; the pick-up animation is the real test.)
- Which animal's carry suits which fish? The animations were made for that animal's skeleton.
- Does the trunk give a stowed fish back once it has a small-animal carry?
