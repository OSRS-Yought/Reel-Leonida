# fish-tap

*Optional native plugin for Reel Leonida. Written by Claude (Anthropic) with Yought (OSRS-Yought). MIT.*

`fish-tap.asi` gives the mod the **exact weight the game's catch card shows**. Without it the mod still works and estimates each weight from the species' range.

## What it does

At every catch the game's own fishing script calls `STATS::_STAT_FISH_CAUGHT(fish, size class, weight in lb)`. VISE has an official **native tracer** that can record chosen game calls. fish-tap asks the tracer for that one call (and its neighbour `_STAT_FISH_WEIGHED`, logged for research) and passes each hit to the mod's Luau scripts as a VISE event.

- **It does not patch the game.** The only hook involved is VISE's own tracer hook, which VISE installs while the tracer is on and removes when it is off.
- **It is off unless you are fishing.** The mod's script asks for weights only while a rod is out, and has to keep asking every second. When the rod goes away, or the script stops or reloads, the plugin turns the tracer off within three seconds and puts its settings back.
- **It backs off.** If the tracer is already on (for example `[tracer] enabled = true` in `vise.ini`, or another tool), or holds someone's capture, fish-tap leaves it alone and the mod estimates weights instead. If another tool takes the tracer over while fish-tap has it, fish-tap stops for the rest of the session and changes nothing.
- **No files, no threads, no network, no game calls.** It imports only `KERNEL32.dll` and `msvcrt.dll`.

## Events

| Event | Direction | Payload |
|---|---|---|
| `reel_leonida.fish_tap.query` | script → plugin | none. The plugin answers with `status`. |
| `reel_leonida.fish_tap.arm` | script → plugin | a number: lease in ms (max 60000). `0` ends the lease. |
| `reel_leonida.fish_tap.status` | plugin → script | `{ plugin, version, state, reason }`. Sent on load, on every change and on `query`. |
| `reel_leonida.fish_tap.catch` | plugin → script | `{ seq, t_us, arg_count, handle_lo, handle_hi, size_class, weight_lb, shape_ok, args[4] }` |
| `reel_leonida.fish_tap.weighed` | plugin → script | `{ seq, t_us, arg_count, u32_0, i32_1, f32_2, args[4] }` (raw, meaning unconfirmed) |

64-bit values are hex strings (`"0x…"`), because a JSON number cannot hold them exactly.

| `state` | Meaning |
|---|---|
| `idle` | Loaded. Tracer untouched. |
| `armed` | Reading catches. |
| `busy` | The tracer is in use by something else right now. Retries each second while asked. |
| `yielded` | Something else took the tracer over. Off until the game restarts. |
| `unavailable` | This VISE build has no tracer, or it cannot hook this game build. Off. |

## Install and remove

Copy `fish-tap.asi` into VISE's `plugins` folder. Delete it to remove. Check the file against the SHA-256 published with the release:

```powershell
Get-FileHash .\fish-tap.asi -Algorithm SHA256
```

## Build it yourself

On Linux (or WSL), with `git`, `cmake`, `g++` and `g++-mingw-w64-x86-64-posix` installed:

```sh
plugins/fish-tap/build.sh
```

This fetches the VISE headers at the revision in [`VISE_PIN`](VISE_PIN), runs the tests, and writes `build/win64/fish-tap.asi` plus its SHA-256. The build is reproducible: the same source and compiler version give the same hash. The GitHub build ([`.github/workflows/fish-tap.yml`](../../.github/workflows/fish-tap.yml)) runs this same script.

## Layout

| File | What it is |
|---|---|
| `src/tap.hpp` | All the behaviour. No Windows code, so the test can run it. |
| `src/main.cpp` | The VISE plugin wrapper: host check, tracer lookup, ticks, events, unload. |
| `tests/tap_test.cpp` | Runs `tap.hpp` against a fake tracer: forwarding, lease, back-off, clean release. |

## Status and open questions

**Not yet run in the game.** It compiles, and the logic passes its tests against a fake tracer. These points are assumptions until a play session confirms them:

1. **Argument layout.** `_STAT_FISH_CAUGHT` is `h,u32,f32->`. A handle is two cells, so we read handle = cells 0–1, size class = cell 2, weight = cell 3. Every event also carries the four raw cells so a wrong guess is visible in the log.
2. **Same handle.** We assume the fish handle in the game's call equals the handle the script sees for the held fish.
3. **Timing.** We assume the call happens before or while the fish is held. The script waits one second before falling back to an estimate.
4. **FPS cost.** While armed, VISE's tracer checks every native call the game's scripts make. This needs a before/after measurement and a long session.
5. **Ounce rounding.** The script rounds pounds to the nearest ounce. The catch card may truncate instead.

Compatibility: built against VISE v0.9.0 headers. Needs plugin ABI 1.3 or newer and a VISE build that has the native tracer. Game hook availability is VISE's (Windows x64 build 1.0.2.1).
