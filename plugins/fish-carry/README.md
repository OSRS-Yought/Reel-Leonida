# fish-carry

*Research plugin for Reel Leonida. Written by Claude (Anthropic) with Yought (OSRS-Yought). MIT.*

**Status: research build 0.0.24. Most of this page describes 0.0.2 and is out of date.** Since then the plugin has grown past what the list under "What it does and does not do" says: it also resolves character addresses for the fish's pose, adds entries to the game's item, name and loot tables in memory so a stowed fish shows in vehicle storage (all taken out again when the plugin stops), hooks one more game function to log item links, and can record native calls to files in `_research-logs`. The research parts come out and this page is rewritten for the release build.

`fish-carry.asi` lets the mod choose **how the game carries a dead fish**, and lets a script **shift and turn** what is carried.

## Why

GTA VI gives every land animal, bird and reptile its own way of being picked up and carried (an iguana by the tail, an ibis by the neck, a pelican under the arm). It keeps that in a table: animal model → carry. 161 animals are in the table. **No fish is.** A dead fish that has been made carriable therefore falls through to the game's generic rule and is slung over the shoulder like a deer, whatever its size. How this was found is in [`research/carry-internals/README.md`](../../research/carry-internals/README.md).

The game reads that table through one small function (16 callers go through it). VISE has an official way for a plugin to put its own function in front of a game function ([hooks](https://github.com/letilav0/VISE/blob/main/docs/hooks.md)). fish-carry uses it: for the models a script names it answers "carry it like *this*", and every other question goes to the game untouched.

## What it does and does not do

- **Nothing until asked.** Loading the plugin changes nothing. The hook is only placed when a Luau script first sends `set`.
- **One hook, placed and removed by VISE.** VISE checks the function's first 16 bytes before it hooks, so on any other game build the hook is refused and the plugin turns itself off. VISE takes the hook out when the plugin stops.
- **`set` writes nothing into the game's data.** The game's own table is never changed.
- **`resolve` calls two of the game's own functions, and only `resolve` does.** Both only read: one turns a script handle into the character's address, the other gives that character's skeleton state. It exists because VISE 0.9.0's pose service looks a handle up with its high half zeroed, which finds nobody in this build, while it does accept the address. Before a call the plugin checks the game build and the first 16 bytes of each function. The calls run on the script tick, where VISE makes the same call.
- **`pose` does write into the game's data, and only `pose` does.** A carry's animation set has six slots, each with a position (metres) and a rotation (degrees) for the carried thing; the game's own data uses them for 18 slots. `pose` writes those 24 bytes of one slot in the loaded carry data (never the files on disk). The animation set belongs to an animal, so that animal is carried with the same shift until the values are put back. The first values of every slot are kept and written back on `pose_reset` and when the plugin stops. Before a write the plugin checks the game build, that the object names itself with the asked key, and that the slot holds plausible values now; shifts over 2 m and turns over 360 degrees are refused. Writes go through `WriteProcessMemory`, so a bad address is a refusal and not a crash.
- **It only answers for the animal table** (kind 1), and only with a carry the game has loaded: a config hash the game does not know is refused.
- **No files, no threads, no network, no game natives.** It imports only `KERNEL32.dll` and `msvcrt.dll`. Its memory reads (the list of loaded carry configs, the list of animation sets) go through `ReadProcessMemory`, so a bad address is a refusal and not a crash.
- **GTA VI 1.0.2.1 only** (`game_scarlett_master.exe`, image size 184995840). Any other build: off.

The hook function runs on whatever game thread asks, outside VISE's fault guard. It is a dozen instructions: compare the kind, look the model up in a list of at most 64 rows, answer or pass on.

## Events

| Event | Direction | Payload |
|---|---|---|
| `reel_leonida.fish_carry.set` | script → plugin | text with two numbers: `"0x<model key> 0x<carry config>"`. Adds or changes a row. |
| `reel_leonida.fish_carry.clear` | script → plugin | `"0x<model key>"` forgets that row; anything else forgets every row. |
| `reel_leonida.fish_carry.query` | script → plugin | none. The plugin answers with `status`. |
| `reel_leonida.fish_carry.status` | plugin → script | `{ plugin, version, state, reason, rows, hits }`. Sent on load, after every `set` / `clear`, and on `query`. `hits` counts the questions the plugin has answered. |

| `reel_leonida.fish_carry.pose` | script → plugin | `"0x<animation set> <slot 0-5> <x> <y> <z> <rx> <ry> <rz>"`: metres, then degrees. |
| `reel_leonida.fish_carry.pose_reset` | script → plugin | none. Every changed slot goes back to the game's own values. |
| `reel_leonida.fish_carry.pose_status` | plugin → script | `{ plugin, ok, reason, changed }` after every `pose` / `pose_reset`. `reason`: `bad_request`, `out_of_range`, `unknown_action_set` (also on another game build), `unexpected_layout`, `unreadable`, `unwritable`, `too_many_poses`, `reset_failed`. |
| `reel_leonida.fish_carry.resolve` | script → plugin | text `0x<low half> 0x<high half>` of a 16-byte script handle. |
| `reel_leonida.fish_carry.resolved` | plugin → script | `{ plugin, ok, reason, lo, hi, ped, skeleton }`: the character's address and its skeleton state's address as `0x…` text. `reason`: `bad_request`, `wrong_build`, `not_found`, `no_skeleton`. |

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
| `src/pose.hpp` | Shift and turn: finds an animation set, checks it, writes a slot, puts it back. No Windows code. |
| `src/main.cpp` | The VISE plugin wrapper: host and build check, events, the hook function, memory reads and writes. |
| `tests/carry_test.cpp` | Runs `carry.hpp` and `pose.hpp` against a fake game: rows, refusals, hook retry, kind filter, pose parsing, writes, restore, refusals. |

## Open questions

- Answered 2026-12-19: the game's pick-up uses the answer and keeps it; the iguana carry suits hand-sized fish; the trunk still does not give a stowed fish back.
- Does the game read a slot's shift and turn while a carry is running, or only when it starts? Which of the six slots is used when?
- Big fish: caiman, bobcat and snapping turtle carries are the candidates; the fish's tail droops where nothing holds it.
- A release needs the fish's own animation set (a copy with its own shift) instead of changing an animal's.
