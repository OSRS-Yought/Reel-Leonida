# Reel Leonida 0.1 "Keep & Sell" Implementation Plan

*Written by Claude (Anthropic) for Yought (OSRS-Yought), 2026-12-19. Status: **draft for review**. No game code is changed by this document.*

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A playable 0.1: catch a fish, see a catch card, keep or release it, view the cooler from a pause-style screen, sell at blipped sell points for wallet money at prices that shift with what you sell, and have all of it survive saving and loading.

**Architecture:** One watched entry script (`scripts/reel_leonida.luau`) wires small modules under `scripts/lib/reel_leonida/`. Rules (inventory, prices, market, save format, catch flow) are pure Luau with no game calls and are tested offline. Everything that touches the game or VISE's game UI lives in `game/` and is checked in play sessions. The fish-tap plugin is required (Yought, 2026-12-18; this replaces the design's "optional"): weights are the game's own, and without the plugin the mod stays off.

**Tech Stack:** Luau on VISE 0.9.0 (`vise.native`, `vise.gameui`, `vise.story`, `vise.storage`, VISE's `ui_kit`, `prompt_helpers`, `game_ui` libraries), GTA VI Xbox Series build 1.0.2.1 under VODKA. Offline tests with the `luau` CLI through `tests/luau/run.py`.

**Spec:** [`docs/design/2026-12-18-fishing-mod-design.md`](../design/2026-12-18-fishing-mod-design.md) (approved). Phase 0 facts: [`research/phase0/README.md`](../../research/phase0/README.md).

**Builds on:** pull request #2 (fish-tap). This plan uses its Luau files as they are: `game/fishing.luau`, `catch/fish_tap.luau`, `catch/weight.luau`, `data/species.luau`, and `tests/luau/run.py`. Merge #2 first, or start the 0.1 branch from its branch.

## Global Constraints

- **Game adapter.** Only files in `scripts/lib/reel_leonida/game/` may call `vise.native`, `vise.gameui`, `vise.story`, or VISE's UI libraries. (The design says `scripts/fishing/game/`. VISE's `require` only loads from `scripts/lib/`, so the real path is `scripts/lib/reel_leonida/game/`, as in PR #2.)
- **Guarded calls.** Every game call goes through `game/guard`. A failure logs once, switches that one feature off, and never raises into the tick.
- **Inactive during missions.** No card, prompt, keep or sale while a mission is active.
- **fish-tap is required.** When `FishTap.present()` is still false 10 seconds after the first tick, the mod logs `[reel] fish-tap.asi is not loaded: Reel Leonida is off. Copy it to the plugins folder and restart the game.`, shows the same words once as a card, and does nothing else that session. An estimate (`≈`) is only the rare fallback for a single catch the plugin gave no reading for.
- **No weight that contradicts the catch card.** A weight is shown as exact only when `source == "game"`. Estimates are always marked `≈`.
- **Saves are versioned and never silently discarded.**
- **Anti-goals (design §3):** no installers or helper programs, no network, no faked input, no writes into other mods' files, nothing copied from Fishing Reimagined. Prices and tables are our own numbers.
- **Input:** never bind LS+RS (the game's focus control).
- **Native calls only on ticks**, never at script load.
- **Log prefix** `[reel] ` on every line, so a session can be read with one filter.
- **Naming and credit:** the owner is "Yought" everywhere. File headers follow PR #2: `-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).`
- **Each `.luau` file stays under 262,144 bytes** and passes VISE's `validate-luau-scripts.py --strict`.

## Review Focus

Things the design implies but does not spell out, most likely to bite first. Each has a test in the task that owns the code.

1. **The player loads an older story save mid-session.** The cooler and market must become that save's, not stay as they were. (Task 8)
2. **A save written by a newer version, or a damaged one.** It is kept untouched, saving is switched off for that load, and the log says why. (Tasks 7, 8)
3. **The wallet refuses a payment.** No fish leave the cooler and the market does not move. (Task 6)
4. **Keep is pressed twice, or a script hot-reload lands while a fish is held.** Exactly one record, no error. (Task 4)
5. **The in-game day goes backwards** (older save, or a clock change by another mod). The market does not recover or flood from a negative number of days. (Task 5)

---

## File map

```
scripts/
  reel_leonida.luau                    entry: wiring, tick order, hot reload, unload        (Task 12)
  reel_leonida_probe.luau              Round 1 research script, deleted before release      (Task 1)
  lib/reel_leonida/
    game/guard.luau                    guarded native and API calls                         (Task 2)
    game/fishing.luau                  (PR #2) + remove_fish, lure_model                    (Task 2)
    game/world.luau                    position, clock and day, mission flag, wallet        (Task 9)
    game/buyers.luau                   staff and spawned buyers, who the player faces       (Task 11)
    game/ui.luau                       card, prompts, blips, screens                        (Task 9)
    catch/fish_tap.luau, weight.luau   (PR #2, unchanged)
    catch/flow.luau                    held → weighed → kept or released                    (Task 4)
    inventory/fish.luau                one fish record, weight text                         (Task 3)
    inventory/cooler.luau              container with a capacity                            (Task 3)
    economy/price.luau                 price of one fish                                    (Task 5)
    economy/market.luau                per-category demand, recovery, wanted fish          (Task 5)
    economy/sell.luau                  quote and commit a sale                              (Task 6)
    persist/save.luau                  text format, version, migration                      (Task 7)
    persist/store.luau                 story-save or vise.storage backend, load detection   (Task 8)
    ui/catch_card.luau                 card text                                            (Task 10)
    ui/cooler_screen.luau              cooler rows                                          (Task 10)
    ui/sell_screen.luau                sell rows                                            (Task 11)
    data/species.luau                  (PR #2) + price_per_lb, full roster                  (Task 5)
    data/sell_points.luau              sell point rows                                      (Task 11)
    data/tuning.luau                   every number balanced in testing                     (Task 3)
tests/luau/
  run.py                               (PR #2) + storage, time and gameui stand-ins         (Task 3)
  *_test.luau                          one per pure module
```

Shared types, defined in `inventory/fish.luau` and used by name everywhere:

```luau
export type Fish = {
    species: string,                 -- model name, e.g. "crf_permit_generic_m_00"
    oz: number,                      -- whole ounces
    source: "game" | "estimated",
    size_class: string?,             -- "0x%08X", only from the game
    lure: string?,                   -- tackle model ID text
    x: number, y: number, z: number,
    day: number, hour: number,       -- in-game day index and hour
    unix: number,                    -- real time, vise.time.now()
}
export type State = {
    version: number,
    cooler: { capacity: number, fish: { Fish } },
    market: { last_day: number, mult: { [string]: number } },   -- keys "salt" and "fresh", only when ~= 1
}
```

`data/tuning.luau` returns these values (all **guesses to balance in play**):

| Key | Value | Meaning |
|---|---|---|
| `COOLER_CAPACITY` | 12 | fish the 0.1 cooler holds |
| `WEIGHT_WAIT` | 1.0 | seconds to wait for fish-tap's reading of a catch before falling back to an estimate |
| `POLL_EVERY` | 0.1 | seconds between catch polls |
| `SIZE_BONUS` | 0.5 | extra price per lb at the top of a species' range |
| `DEFAULT_PRICE_PER_LB` | 8 | species with no price yet |
| `FLOOD_STEP` | 0.02 | multiplier a category (saltwater or freshwater) loses per fish sold |
| `RECOVER_PER_DAY` | 0.15 | multiplier regained per in-game day |
| `MULT_MIN`, `MULT_MAX` | 0.5, 2.0 | clamp (design §7.4) |
| `WANTED_COUNT`, `WANTED_BONUS` | 2, 1.5 | wanted species per day and their bonus |
| `TOP_BONUS` | 1.25 | extra a day's top buyer pays for their category |
| `DEMAND_HIGH`, `DEMAND_MEDIUM` | 0.9, 0.7 | category multiplier at or above which demand reads `HIGH`, `MEDIUM`; below is `LOW` |
| `BUYER_NEAR`, `BUYER_FAR` | 60, 120 | metres at which a spawned buyer appears and is removed |
| `FOCUS_GRACE` | 6.0 | seconds the SELL FISH row stays after the player stops facing a buyer |
| `MAX_DAY_JUMP` | 30 | most days the market advances in one step |

---

## Test rounds

Six play sessions, matching the design's 4–6 estimate. For each round Claude copies only this mod's files into the runner's `scripts\` folder (hot reload picks them up), Yought plays the steps, and Claude reads `[reel]` lines in `vise.log` live. **Back up your save before Rounds 1, 2 and 4**: they delete a fish entity, write to story saves and change wallet money.

| Round | After task | You do (about) | Passes when |
|---|---|---|---|
| **1. Probe** | 1 | 20 min, steps in Task 1 | Each of the seven unknowns has a yes or no in the log |
| **2. Keep or release** | 4, 9, 10 | Catch 5 fish. Keep 3, release 2. Then move `fish-tap.asi` out of `plugins`, restart and look | 3 records with the right species; the card's weight equals the game's card to the ounce; with the plugin moved out the mod shows its one "fish-tap is not loaded" card and nothing else; you can walk, cast and catch again after each keep |
| **3. Cooler and saves** | 8, 10 | Open the cooler screen. Keep fish until full. Save, quit, start, load. Then load a save from before the session | Screen lists every fish; a full cooler refuses a keep with a clear prompt; fish survive quit and load; the older save shows its own (emptier) cooler |
| **4. Selling** | 6, 11 | Find the buyer blips on the map. At each, hold the focus button (LT) on the buyer and choose SELL FISH (X). Then focus a passer-by. Note wallet before and after | Blips show with buyer names; buyers have a SELL FISH row beside their own rows and nobody else has one; wallet rises by exactly the quoted total; sold fish leave the cooler; a second fish of the same water (saltwater or freshwater) quotes lower |
| **5. Market, missions, long session** | 12 | Sleep two in-game days and recheck prices. Start a mission while holding a rod. Then fish for 60+ minutes with your other mods on | Prices recover toward normal; wanted species show a bonus; nothing of ours appears during the mission; no `[reel]` errors, no FPS drop you can feel |
| **6. Release candidate** | 13 | Install from the release zip by following the README on a clean `scripts\` copy, play 15 minutes, then uninstall by deleting the listed files | README steps work as written; after uninstall the game runs and loads the same save with no errors |

A round that fails gets fixed and repeated before the next one starts.

---

### Task 1: Probe script and Round 1

Seven things 0.1 depends on have never been tried in the game. Find out before building on them.

**Files:**
- Create: `scripts/reel_leonida_probe.luau`
- Create: `research/0.1-probe/README.md` (results, written after the round)

**Interfaces:**
- Produces: the answers below, recorded in `research/0.1-probe/README.md`. Tasks 9 to 11 name which answer they depend on.

- [ ] **Step 1: Write the probe.** One watched script, every action behind its own key, every result one `[reel-probe]` log line. All native calls through `pcall`. It does nothing until a key is pressed.

| Key | Probe | Calls | Decides |
|---|---|---|---|
| F5 | **P1 Remove a held fish.** Only when `PED::_GET_FIRST_ENTITY_PED_IS_CARRYING` returns a ped | `ENTITY::DELETE_ENTITY` with `"h->"`; if the fish still exists next tick, `PED::DELETE_PED` with `"h->"` | How `remove_fish` works, and whether the player is left stuck in the hold pose |
| (auto, while a fish is held) | **P2 Prompt while holding** | `require("prompt_helpers").on(fish, "KEEP")`, then `vise.gameui.prompt("KEEP")` 3 s later; log `pressed` for each | Which prompt the Keep button uses |
| F6 | **P3 Wallet** | `vise.native.resolve("VISE::_ADD_CASH")`; read with delta 0; add 1; read (`"u32,i64->i64"`, wallet `0x96F2DE61`) | Whether sales can pay |
| F7 | **P4 Story save blob** | `vise.gameui.save_get("Reel Leonida Probe")`, then `save_set` with a counter | Which save backend 0.1 uses |
| F3 | **P5 Blip** at the player | `require("game_ui").map.blip(coords, { text = "Fish Stand (probe)" })`, then again with no text | Blips and whether free-text names work |
| F1 | **P6 Screens** | `require("ui_kit")` opens a `UI.pause` page with three info rows; also `vise.gameui.pause.row_add("Reel Leonida")` and log what selecting it does | How the cooler screen opens |
| F11 | **P7 Mission flag and clock** | `vise.story.is_mission_active()`; `CLOCK::GET_CLOCK_HOURS`, `GET_CLOCK_DAY_OF_MONTH`, `GET_CLOCK_MONTH`, `GET_CLOCK_YEAR` (`"->i32"`) | Mission gate and day counting |

- [ ] **Step 2: Validate.** Run: `python3 <VISE checkout>/scripts/validate-luau-scripts.py scripts --strict --check`. Expected: 0 errors, 0 warnings.

- [ ] **Step 3: Round 1 with Yought.** Steps for the player, in order: back up your save. Catch a fish and watch for a KEEP prompt; press it if one shows. Catch another and press F5 while holding it, then walk and cast again. Press F6, F7, F3 (then open the map), F1 (then open the pause menu and select "Reel Leonida"), F11. Start any mission and press F11 again. Sell points are no longer marked in this round: buyers are found by facing them (Task 11). Keys taken on that PC, so not used here: F2 (VISE mouse look), F4 and Insert (VISE menu), F8 (VODKA follow camera), F9 (FPS overlay), F10 (VODKA graphics menu).

- [ ] **Step 4: Write `research/0.1-probe/README.md`** with a yes or no and the log evidence for P1 to P7. Where an answer is no, write the fallback from the table below into the task that depends on it before starting that task.

| If this fails | Fallback |
|---|---|
| P1: player stuck after delete | Let the game's own release run, then delete the fish as soon as the carry ends (Phase 0 showed it still exists 1.5 m away) |
| P2: neither prompt shows or reads | Keep on a key and pad button shown in the card text. **Ask Yought which button** |
| P3: `_ADD_CASH` absent | Stop and ask. Selling without the game wallet is out of scope |
| P4: save blob unavailable | `vise.storage` backend only (one cooler for all playthroughs), noted in the README |
| P5: free text fails | Blip with a stock label; buyer name only on the sell prompt |
| P6: `ui_kit` missing or pause row cannot open our page | Cooler opens from the kit's shared Mods page or a key. A real pause-menu row moves to 0.2 |
| P7: mission flag is nil | Treat nil as "in a mission" only when a story flow is running; ask if still unclear |

- [ ] **Step 5: Commit** the probe and the results. Message: `Add 0.1 probe script and Round 1 results`.

---

### Task 2: Guard and fishing adapter additions

**Files:**
- Create: `scripts/lib/reel_leonida/game/guard.luau`
- Modify: `scripts/lib/reel_leonida/game/fishing.luau` (use `Guard.call`; add two functions)
- Test: `tests/luau/guard_test.luau`

**Interfaces:**
- Produces:
  - `Guard.call(name: string, sig: string, ...any): ...any` returns nil after a failure and logs `[reel] game call failed and is now off: <name> (<error>)` once.
  - `Guard.try(feature: string, fn: (...any) -> ...any, ...any): ...any` same contract for non-native APIs (`vise.gameui.*`, library calls).
  - `Guard.off(name: string): boolean`
  - `Fishing.remove_fish(fish: string): boolean` (method chosen by P1)
  - `Fishing.lure_model(ped: string): string?` tackle model ID text, from `OBJECT::_GET_FISHING_TACKLE_ENTITY` then `ENTITY::GET_ENTITY_MODEL`.

- [ ] **Step 1: Write the failing test** `guard_test.luau`:

```luau
local Guard = require("reel_leonida/game/guard")
local calls = 0
local function boom() calls += 1; error("nope") end
check(Guard.try("demo", boom) == nil, "a failing call returns nil")
check(Guard.try("demo", boom) == nil and calls == 1, "a failed feature is not called again")
check(Guard.off("demo") and not Guard.off("other"), "off() reports the failed feature only")
check(TEST.log_count("now off: demo") == 1, "the failure is logged once")
local a, b = Guard.try("fine", function(x) return x, x * 2 end, 4)
check(a == 4 and b == 8, "results pass through")
```

- [ ] **Step 2: Extend `tests/luau/run.py`'s prelude** so every later test can use it: a `check(cond, what)` global that counts failures and makes the file exit non-zero; `vise.log` records lines; `TEST.log_count(text)`; `vise.native.call` raises unless `TEST.native[name]` is set to a function. Keep `fish_tap_test.luau` passing unchanged.
- [ ] **Step 3: Run** `python3 tests/luau/run.py`. Expected: `guard_test` fails with `no module reel_leonida/game/guard`.
- [ ] **Step 4: Implement `guard.luau`**, move `fishing.luau`'s private `call` onto `Guard.call`, add `remove_fish` and `lure_model`.
- [ ] **Step 5: Run** `python3 tests/luau/run.py`. Expected: all files pass.
- [ ] **Step 6: Commit.** `Add guarded game calls; fishing adapter can remove a fish`.

---

### Task 3: Fish records, cooler, tuning

**Files:**
- Create: `scripts/lib/reel_leonida/inventory/fish.luau`, `inventory/cooler.luau`, `data/tuning.luau`
- Test: `tests/luau/inventory_test.luau`

**Interfaces:**
- Produces:
  - `Fish.new(fields: { [string]: any }): (Fish?, string?)` rejects a missing species, `oz < 1`, or a source other than `"game"`/`"estimated"`; rounds `oz` to a whole number.
  - `Fish.weight_text(f: Fish): string` gives `"16 lb 1 oz"`, `"9 oz"` under a pound, and a leading `"≈ "` when estimated.
  - `Cooler.new(capacity: number, fish: { Fish }?): Cooler`; `cooler:add(f): (boolean, "full"?)`; `cooler:remove(index: number): Fish?`; `cooler:list(): { Fish }` (catch order); `cooler:count(): number`; `cooler:free(): number`; `cooler.capacity`.
  - `Tuning` table with the keys in the table above.

- [ ] **Step 1: Write the failing test:**

```luau
local Fish = require("reel_leonida/inventory/fish")
local Cooler = require("reel_leonida/inventory/cooler")
local function permit(oz, source)
    return Fish.new({ species = "crf_permit_generic_m_00", oz = oz, source = source or "game",
        x = 1, y = 2, z = 3, day = 100, hour = 7, unix = 1797000000 })
end
check(Fish.weight_text(permit(257)) == "16 lb 1 oz", "pounds and ounces")
check(Fish.weight_text(permit(9)) == "9 oz", "under a pound")
check(Fish.weight_text(permit(80, "estimated")) == "≈ 5 lb 0 oz", "estimates are marked")
check(Fish.new({ species = "x", oz = 0, source = "game" }) == nil, "zero weight refused")
check(Fish.new({ species = "x", oz = 5, source = "guess" }) == nil, "unknown source refused")
local c = Cooler.new(2)
check(c:add(permit(257)) and c:add(permit(252)), "two fit")
local ok, why = c:add(permit(238))
check(ok == false and why == "full" and c:count() == 2, "a full cooler refuses and keeps its fish")
check(c:remove(1).oz == 257 and c:list()[1].oz == 252 and c:free() == 1, "remove keeps order")
check(c:remove(9) == nil, "a bad index removes nothing")
```

- [ ] **Step 2: Run.** Expected: fails with `no module reel_leonida/inventory/fish`.
- [ ] **Step 3: Implement** the three files.
- [ ] **Step 4: Run.** Expected: pass.
- [ ] **Step 5: Commit.** `Add fish records and the cooler container`.

---

### Task 4: Catch flow

A state machine with no game calls. The entry script feeds it what the adapter sees each poll.

**Files:**
- Create: `scripts/lib/reel_leonida/catch/flow.luau`
- Test: `tests/luau/flow_test.luau`

**Interfaces:**
- Consumes: `Weight.resolve(handle, model_id, ctx)` (PR #2), `Species.by_id`, `Fish.new`, `Cooler`, `Tuning.WEIGHT_WAIT`.
- Produces:
  - `Flow.new(deps): Flow` where `deps = { cooler: Cooler, resolve = Weight.resolve, remove_fish: (string) -> boolean, on_change: (view: View?) -> (), on_kept: (Fish) -> () }`.
  - `flow:poll(dt: number, snap: Snap)` with `Snap = { fish: string?, model: string?, lure: string?, x: number, y: number, z: number, day: number, hour: number, unix: number, in_mission: boolean }`.
  - `flow:keep(): (boolean, string?)` reasons: `"nothing_held"`, `"not_weighed"`, `"unknown_species"`, `"full"`, `"remove_failed"`, `"mission"`.
  - `flow:snapshot(): any` and `Flow.new(deps, snapshot)` for hot reload.
  - `View = { species_name: string, weight: Weight?, known: boolean, can_keep: boolean, reason: string? }`, passed to `on_change` when it changes and `nil` when the fish is gone.

Behaviour the tests pin:
- A new `snap.fish` handle starts a hold. The weight is resolved at once if fish-tap already reported that handle, otherwise after `WEIGHT_WAIT` seconds of polls.
- A model not in `Species.by_id` gives `known = false`, `can_keep = false`, reason `"unknown_species"`, and one log line `[reel] unknown fish model <id>` per model per session.
- A known species with no range and no game weight gives `can_keep = false`, reason `"not_weighed"`.
- `keep()` builds the record, calls `cooler:add`, then `remove_fish`. If `remove_fish` returns false the record is taken back out and the reason is `"remove_failed"`.
- After a successful `keep()` the same handle is ignored until it stops being held, so a second press or a late poll cannot add it again.
- `in_mission = true` clears the view and refuses `keep()`.

- [ ] **Step 1: Write the failing test.** One case per bullet above, plus: a snapshot taken mid-hold and given to a new `Flow` keeps the hold, and one `keep()` after it yields one record. Use a fake `resolve` returning `{ weight_oz = 257, weight_lb = 16.0625, source = "game" }` and a fake `remove_fish`.
- [ ] **Step 2: Run.** Expected: fails with `no module reel_leonida/catch/flow`.
- [ ] **Step 3: Implement `flow.luau`.**
- [ ] **Step 4: Run.** Expected: pass.
- [ ] **Step 5: Commit.** `Add the catch flow: hold, weigh, keep or release`.

---

### Task 5: Species roster, price and market

**Files:**
- Create: `tools/gen_species.py`, `scripts/lib/reel_leonida/economy/price.luau`, `economy/market.luau`
- Modify: `scripts/lib/reel_leonida/data/species.luau` (generated roster; add `price_per_lb`)
- Modify: `NOTICE.md` (how the roster is derived)
- Test: `tests/luau/economy_test.luau`

**Interfaces:**
- Produces:
  - `Species.by_id[model_id]` and `Species.by_model[model_name]`, rows `{ name, model, id, water: "salt" | "fresh", min_lb: number?, max_lb: number?, price_per_lb: number? }`.
  - `Price.quote(f: Fish, s: Species?, buyer_mod: number, mult: number): number` whole dollars, at least 1.
  - `Market.new(state: { last_day: number, mult: { [string]: number } }?, wanted_pool: { string }): Market` (`wanted_pool` is the list of models that can be wanted); `market:advance(day: number)`; `market:multiplier(species: string, water: Water, day: number): number` (the category's multiplier, times the wanted bonus when that species is wanted, clamped); `market:sold(water: Water)`; `market:trend(water: Water): -1 | 0 | 1`; `market:demand(water: Water): "HIGH" | "MEDIUM" | "LOW"`; `Market.top_buyer(day: number, water: Water, buyer_ids: { string }): string` the buyer who pays most for that water today; `market:state()`; with `Water = "salt" | "fresh"`; `Market.wanted(day: number, models: { string }): { string }`.

Decisions:
- **Demand is per category, not per fish** (Yought, 2026-12-18: with about 50 species a per-fish list is unreadable). Two categories: saltwater and freshwater. Every sale lowers its category; days raise it back. On top of that, two named fish are wanted each day and pay a bonus. Contracts (a buyer asks for a number of one fish at a set price) are the next step after wanted fish and come with restaurant orders, after 0.1. Demand is the same at every buyer in 0.1, except for the day's top buyer.
- **Top buyer** (Yought, 2026-12-18, after the game's stolen-goods buyers). Each day one buyer is the top payer for saltwater and one for freshwater: `Market.top_buyer` is a pure function of the day, `buyer_ids[((day × 2654435761 + (water == "fresh" and 40503 or 0)) % 2^32) % n + 1]` with the ids sorted. At that buyer the category reads `HIGHEST` in place of its demand word and pays `TOP_BONUS` on top (the entry script passes `buyer_mod × TOP_BONUS` to the quote). Selling there still lowers the category.
- **Roster.** `tools/gen_species.py <peds.json>` reads the model names from a local copy of DurtyFree's dump (never committed), keeps `crf_*` fish plus an explicit list of shark, ray and eel models, computes each ID as the low 64 bits of MurmurHash3 x64-128 seed 0 of the lowercased name, and writes `species.luau`. Display names for species not yet caught are derived from the model name and marked `-- name unverified`. Ranges and prices stay hand-kept in a small table inside the tool for the six caught species; the rest have no range and use `DEFAULT_PRICE_PER_LB`. `water` is `"fresh"` for models on a hand-kept freshwater list in the tool (bass, catfish, gar and the like, checked against the dump's names) and `"salt"` for the rest, marked `-- water unverified` until the fish is caught. The six caught species are all saltwater.
- **Starting prices per lb (placeholders, ours):** porgy 6, parrotfish 8, Spanish mackerel 9, cobia 11, permit 12, red snapper 14.
- **Price formula.** `lb = oz / 16`; `q` = where `lb` sits in the species range, clamped 0 to 1, or 0 with no range; `price = round(price_per_lb × lb × (1 + SIZE_BONUS × q) × buyer_mod × mult)`, minimum 1.
- **Market.** `sold(water)` subtracts `FLOOD_STEP` from that category (floor `MULT_MIN`). `demand(water)` reads the category multiplier against `DEMAND_HIGH` and `DEMAND_MEDIUM`. `advance(day)` moves every stored multiplier toward 1.0 by `RECOVER_PER_DAY × days`, where `days = clamp(day − last_day, 0, MAX_DAY_JUMP)`, drops entries that reach 1.0, and sets `last_day = day` even when `day` is lower. `multiplier` = `clamp(mult × (wanted and WANTED_BONUS or 1), MULT_MIN, MULT_MAX)`.
- **Wanted** is a pure function of the day, so it needs no saved state: `seed = (day × 2654435761) % 2^32`; first pick `seed % n`; second pick `(seed // n) % (n − 1)`, skipping the first. The entry script passes the species that have a range as `wanted_pool` in 0.1.

- [ ] **Step 1: Write the failing test:**

```luau
local Price = require("reel_leonida/economy/price")
local Market = require("reel_leonida/economy/market")
local Species = require("reel_leonida/data/species")
local P = "crf_permit_generic_m_00"
local permit = Species.by_model[P]
local f = { species = P, oz = 257, source = "game" }
check(Species.by_id["0x8D8BB9C60CC63D76"] == permit, "roster is keyed both ways")
check(Price.quote(f, permit, 1.0, 1.0) == 233, "16 lb 1 oz permit at the fish market")
check(Price.quote(f, permit, 0.7, 1.0) == 163, "same fish at a bait shop")
check(Price.quote({ species = "x", oz = 1, source = "game" }, nil, 0.7, 0.5) == 1, "never below $1")
local day = 1000
while table.find(Market.wanted(day, { P, "a", "b", "c" }), P) do day += 1 end   -- a day permit is not wanted
local m = Market.new({ last_day = day, mult = {} }, { P, "a", "b", "c" })
check(m:demand("salt") == "HIGH", "a fresh market wants everything")
m:sold("salt"); m:sold("salt"); m:sold("salt")
check(math.abs(m:multiplier(P, "salt", day) - 0.94) < 1e-9 and m:trend("salt") == -1, "three saltwater sales flood by 0.06")
check(m:multiplier("some_bass", "fresh", day) == 1.0 and m:trend("fresh") == 0, "freshwater is untouched")
m:advance(day + 1)
check(m:multiplier(P, "salt", day) == 1.0 and next(m:state().mult) == nil, "a day recovers it and clears the entry")
for _ = 1, 40 do m:sold("salt") end
check(m:multiplier(P, "salt", day) == 0.5 and m:demand("salt") == "LOW", "the floor holds")
m:advance(day - 5)
check(m:state().last_day == day - 5 and m:state().mult.salt == 0.5, "a day going backwards changes nothing but the day")
local ids = { "anchor", "chucks", "market" }
check(table.find(ids, Market.top_buyer(77, "salt", ids)) ~= nil, "the top buyer is one of the buyers")
check(Market.top_buyer(77, "salt", ids) == Market.top_buyer(77, "salt", { "market", "anchor", "chucks" }), "the same day and water give the same buyer, whatever the order")
local w = Market.wanted(77, { "a", "b", "c", "d" })
check(#w == 2 and w[1] ~= w[2], "two different wanted species")
check(Market.wanted(77, { "a", "b", "c", "d" })[1] == w[1], "the same day gives the same answer")
```

- [ ] **Step 2: Run.** Expected: fails with `no module reel_leonida/economy/price`.
- [ ] **Step 3: Write `tools/gen_species.py`,** run it against a local `peds.json`, commit the generated `species.luau`. Check the six Phase 0 IDs in the output match `research/phase0/README.md`.
- [ ] **Step 4: Implement `price.luau` and `market.luau`.**
- [ ] **Step 5: Run.** Expected: pass, and `fish_tap_test` still passes with the new roster.
- [ ] **Step 6: Commit.** `Add the species roster, pricing and the shifting market`.

---

### Task 6: Selling

**Files:**
- Create: `scripts/lib/reel_leonida/economy/sell.luau`
- Test: `tests/luau/sell_test.luau`

**Interfaces:**
- Consumes: `Cooler`, `Market`, `Price.quote`, `Species.by_model`.
- Produces:
  - `Sell.quote(cooler: Cooler, market: Market, mods: { salt: number, fresh: number }, day: number, only: Water?): { lines: { { index: number, fish: Fish, price: number } }, total: number }`. Fish are priced in cooler order, and each one lowers the multiplier for the next fish of its water (a species the roster doesn't know counts as saltwater), on a copy of the market. Nothing real changes. `mods` is the buyer's rate per water (`buyer_mod`, times `TOP_BONUS` where this buyer is the day's top buyer). With `only`, fish of the other water are left out.
  - `Sell.commit(cooler, market, mods, day, pay: (amount: number) -> number?, only: Water?): (number?, string?)` returns the amount paid, or `nil, "empty"` or `nil, "wallet"`.

Order inside `commit`, which the tests pin: quote, then `pay(total)`. If `pay` returns nil, return `nil, "wallet"` with the cooler and market untouched. Otherwise remove every quoted fish, call `market:sold(water)` once per fish, return the total.

- [ ] **Step 1: Write the failing test:** two permits of 257 oz in a cooler on a day permit is not wanted quote `233` then `228` (saltwater multiplier 0.98), total `461`; after `quote` the real saltwater multiplier is still 1.0; `commit` with a `pay` that returns nil leaves 2 fish and multiplier 1.0 and returns `nil, "wallet"`; `commit` with a `pay` that records its argument is called once with `461`, leaves 0 fish and saltwater multiplier 0.96; `commit` on an empty cooler returns `nil, "empty"` and never calls `pay`; with one permit and one freshwater fish, `only = "fresh"` quotes and sells just the freshwater fish and leaves the permit; `mods = { salt = 1.25, fresh = 1.0 }` quotes the first permit at `291`.
- [ ] **Step 2: Run.** Expected: fails with `no module reel_leonida/economy/sell`.
- [ ] **Step 3: Implement `sell.luau`.**
- [ ] **Step 4: Run.** Expected: pass.
- [ ] **Step 5: Commit.** `Add sale quotes and commits`.

---

### Task 7: Save format

**Files:**
- Create: `scripts/lib/reel_leonida/persist/save.luau`
- Test: `tests/luau/save_test.luau`

**Interfaces:**
- Produces:
  - `Save.VERSION = 1`
  - `Save.encode(state: State): string`
  - `Save.decode(text: string): (State?, string?)` errors: `"newer_version"`, `"bad_header"`, `"bad_line <n>"`.
  - `Save.empty(): State`
  - `Save.MIGRATIONS: { [number]: (State) -> State }` empty in 0.1; `decode` runs entries from the file's version up to `VERSION`.

Format: plain text, one record per line, fields split by `|`. It must fit a story-save blob of 4,096 bytes.

```
RL|1
C|12
F|crf_permit_generic_m_00|257|g|0xDEADBEEF|0xBCB496219FFA23DF|-1204.5|388.1|2.3|4012|7|1797000000
M|4012
m|crf_permit_generic_m_00|850
```

`F` fields: species, oz, source (`g` or `e`), size class or empty, lure or empty, x, y, z (one decimal), day, hour, unix. `m` is the multiplier × 1000. Lines starting with a letter this version does not know are kept and written back unchanged, so an older build does not destroy a newer build's additions within the same version.

- [ ] **Step 1: Write the failing test:** encode then decode gives an equal `State` (positions to 0.1); `decode("RL|2\n...")` returns `nil, "newer_version"`; `decode("hello")` returns `nil, "bad_header"`; a fish line with a non-number weight returns `nil, "bad_line 3"`; an unknown `X|...` line survives a decode and encode; a full cooler of 12 fish with the longest model name in the roster plus 20 shifted species encodes to under 4,096 bytes; `decode(Save.encode(Save.empty()))` gives capacity `Tuning.COOLER_CAPACITY` and no fish.
- [ ] **Step 2: Run.** Expected: fails with `no module reel_leonida/persist/save`.
- [ ] **Step 3: Implement `save.luau`.**
- [ ] **Step 4: Run.** Expected: pass.
- [ ] **Step 5: Commit.** `Add the versioned save format`.

---

### Task 8: Save store

Where the text is kept, and noticing that the player loaded a different save.

**Decision (Claude's call, a departure from design §7.1, which names `vise.storage`):** the cooler belongs to a playthrough, so 0.1 keeps it **in the player's story saves** with `vise.gameui.save_get` / `save_set` under the name `Reel Leonida`. `vise.storage` is one file for every playthrough and would show the same fish in every save. `vise.storage` is the fallback when the blob API is unavailable (P4).

**Files:**
- Create: `scripts/lib/reel_leonida/persist/store.luau`
- Modify: `tests/luau/run.py` (stand-ins: `vise.storage` backed by `TEST.storage`; `vise.gameui.save_get/save_set` backed by `TEST.blob = { gen, payload, err }`)
- Test: `tests/luau/store_test.luau`

**Interfaces:**
- Consumes: `Save.encode`, `Save.decode`, `Save.empty`, `Guard.try`.
- Produces:
  - `Store.new(): Store`
  - `store:poll(): State?` call every tick. Returns a state the first time, and again whenever the story save generation changes. Returns nil otherwise.
  - `store:write(state: State): (boolean, string?)`
  - `store:mode(): "story" | "storage" | "off"` and `store:reason(): string?`

Behaviour the tests pin:
- Blob API answers with a number: mode `story`. No payload gives `Save.empty()`.
- Generation changes from 3 to 4 with a different payload: the next `poll` returns the new save's state.
- `save_get` reports `"not_read"`: mode `off`, reason `"not_read"`, `write` returns `false`, and one log line `[reel] saving is off until the next load: not_read`.
- A payload that fails `decode`: mode `off` with the decode error as the reason, nothing is written over the blob, and the raw text is copied to `vise.storage` under `quarantine`.
- Blob API answers `false`: mode `storage`, state read from key `save`.
- `write` in mode `story` passes the generation last seen by `poll`. A `false` answer is returned to the caller and logged once per reason.

- [ ] **Step 1: Write the failing test,** one case per bullet.
- [ ] **Step 2: Run.** Expected: fails with `no module reel_leonida/persist/store`.
- [ ] **Step 3: Implement `store.luau`.**
- [ ] **Step 4: Run.** Expected: pass.
- [ ] **Step 5: Commit.** `Keep the save in story saves, with a storage fallback`.

---

### Task 9: World and UI adapters

Thin wrappers, shaped by Round 1. No offline tests beyond the validator, because the stand-in game would only repeat what we assumed. Rounds 2 to 4 are the test.

**Files:**
- Create: `scripts/lib/reel_leonida/game/world.luau`, `game/ui.luau`

**Interfaces:**
- Consumes: `Guard`, Round 1 answers P2 to P7.
- Produces (`World`):
  - `World.player_pos(ped: string): (number?, number?, number?)` via `ENTITY::GET_ENTITY_COORDS` `"h,b->v3"`.
  - `World.model(entity: string): string?` upper-case text of `ENTITY::GET_ENTITY_MODEL` `"h->u64"`.
  - `World.clock(): { day: number, hour: number }?` with `day = year × 372 + month × 31 + day_of_month`.
  - `World.in_mission(): boolean` from `vise.story.is_mission_active()`; true when the answer is unknown, logged once.
  - `World.wallet_ready(): boolean` (`vise.native.resolve("VISE::_ADD_CASH") ~= nil`).
  - `World.pay(amount: number): number?` adds to the wallet (`0x96F2DE61`, `"u32,i64->i64"`); returns the new balance, or nil when the native answers −1 or fails. Refuses amounts under 1 or over 100,000.
- Produces (`Ui`):
  - `Ui.tick()` once per tick, before anything else in the UI.
  - `Ui.card(title: string, body: string, seconds: number?)` and `Ui.card_clear()` for the catch card (the game's hint box).
  - `Ui.prompt_on(entity: string, text: string): number?`, `Ui.prompt_at(x, y, z, text): number?`, `Ui.prompt_pressed(id): boolean`, `Ui.prompt_text(id, text)`, `Ui.prompt_alive(id): boolean`, `Ui.prompt_remove(id)`.
  - `Ui.blip(x, y, z, name: string): number?`, `Ui.blip_remove(id)`.
  - `Ui.focus_target(player: string): string?` the person the player faces or engages: `PLAYER::GET_PLAYER_INTERACTION_TARGET_ENTITY` `"i32,buf,b,b->b"` with `(0, 16-byte buffer, false, false)`; nil for no one, an invalid handle, or the player.
  - `Ui.row_add(ped: string, text: string): { group: number, row: number }?` adds one row of our own to that person's focus menu, the way the game does it (recorded and replayed in game 2026-12-18): `PLAYER::_REGISTER_INTERACTION_GROUP` `"u32,v3,h,v3,b,b,i32,b,b->i32"` with `(0x40D33625, 0,0,0, ped, 0,0,0, false, false, 0, false, false)`; `PLAYER::_ADD_INTERACTION_OPTION` `"i32,u32->i32"` with `(group, 0x7C4E820A)`; `VISE::_SET_INTERACTION_PROMPT_TEXT` `"i32,buf->"` on the row; `PLAYER::_INCLUDE_INTERACTION` and `PLAYER::_GRANT_INTERACTION` (`"i32->"`). Nil when the game makes no group or no row. No group flag and no group setting: with this group kind the person's own rows (TIP, ORDER, GREET) stay, and the row takes the X button.
  - `Ui.row_pressed(handle): boolean` true once per press: the rising edge of `PLAYER::_GET_HAS_INTERACTION_BEEN_COMPLETED` `"i32->b"` on the row, polled every tick.
  - `Ui.row_remove(handle)` calls `PLAYER::_UNREGISTER_STANDALONE_INTERACTION` on the row, then `PLAYER::_UNREGISTER_INTERACTION_GROUP` on the group (`"i32->"`). Also done for every live row in `Ui.close_all()`.
  - `Ui.screen_open(title: string, rows: { Row }, on_close: (() -> ())?)`, `Ui.screen_update(rows)`, `Ui.screen_close()`, `Ui.screen_is_open(): boolean`, with `Row = { label: string, text: string?, on_select: (() -> ())?, disabled: boolean? }`.
  - `Ui.list_open(rows: { { text: string, enabled: boolean? } }, on_pick: (row: number) -> (), on_close: (() -> ())?): boolean`, `Ui.list_set_enabled(row: number, on: boolean)`, `Ui.list_close()`, `Ui.list_is_open(): boolean`: the game's own small list menu (the one a fridge opens) through VISE's `list_menu_helpers`, opened with `stay_open = true`; `Ui.tick()` calls `ListMenu.update()` every tick and turns `"picked"` into `on_pick` and `"back"` into `on_close`. Tried in game 2026-12-18 on the Rusty Anchor bartender: opens from the SELL FISH press, shows our words in capitals, about three rows at a time.
  - `Ui.entry(label: string, on_open: () -> ())` registers the way into the cooler screen (per P6).
  - `Ui.close_all()` removes every prompt, blip, card and screen this mod made.

- [ ] **Step 1: Implement `world.luau`** against the P3 and P7 results.
- [ ] **Step 2: Implement `ui.luau`** against P2, P5 and P6, using VISE's own libraries (`prompt_helpers`, `game_ui`, `ui_kit`, `list_menu_helpers`). We do not hook native menus (design §7.5).
- [ ] **Step 3: Validate.** Run: `python3 <VISE checkout>/scripts/validate-luau-scripts.py scripts --strict --check`. Expected: 0 errors, 0 warnings.
- [ ] **Step 4: Run** `python3 tests/luau/run.py`. Expected: all existing files still pass.
- [ ] **Step 5: Commit.** `Add world and UI adapters`.

---

### Task 10: Catch card and cooler screen, then Rounds 2 and 3

**Files:**
- Create: `scripts/lib/reel_leonida/ui/catch_card.luau`, `ui/cooler_screen.luau`
- Create: `scripts/reel_leonida.luau` (first version: catch, keep, cooler, saves)
- Test: `tests/luau/ui_text_test.luau`

**Interfaces:**
- Consumes: `Flow`, `View`, `Cooler`, `Market`, `Price.quote`, `Store`, `Ui`, `World`, `Fishing`, `FishTap`.
- Produces:
  - `CatchCard.text(view: View, cooler: Cooler, est_price: number?): (string, string, string)` returns title, body and prompt text.
  - `CoolerScreen.rows(cooler: Cooler, market: Market, day: number): { Row }`.

Exact copy:

| Situation | Title | Body | Prompt |
|---|---|---|---|
| Weighed, room | `PERMIT` | `16 lb 1 oz · about $233 · Cooler 3/12` | `KEEP` |
| No reading for this catch (rare) | `PERMIT` | `≈ 15 lb 2 oz · about $219 · Cooler 3/12` | `KEEP` |
| Waiting for weight | `PERMIT` | `Weighing…` | (none) |
| Cooler full | `PERMIT` | `16 lb 1 oz · Cooler 12/12` | `COOLER FULL` |
| Unknown species | `UNKNOWN FISH` | `Reel Leonida doesn't know this one yet.` | (none) |
| Kept | `KEPT` | `Permit, 16 lb 1 oz · Cooler 4/12` | |

"about $" uses the fish market rate (`buyer_mod` 1.0) at today's multiplier. Cooler screen: title `COOLER 4/12`, one row per fish with label = species name and text = `16 lb 1 oz · $233`, a `▲` or `▼` after the price when `market:trend` of that fish's water is not 0, then a `RELEASE A FISH` row that opens the same list with each row releasing that fish after a `RELEASE? YES / NO` step. An empty cooler shows one row: `Empty. Catch something.`

- [ ] **Step 1: Write the failing test** `ui_text_test.luau` asserting each row of the table above and the three cooler screen cases (empty, one fish with a down arrow, full).
- [ ] **Step 2: Run.** Expected: fails with `no module reel_leonida/ui/catch_card`.
- [ ] **Step 3: Implement `catch_card.luau` and `cooler_screen.luau`.**
- [ ] **Step 4: Run.** Expected: pass.
- [ ] **Step 5: Write the first `scripts/reel_leonida.luau`.** Tick order: `Ui.tick()`; `store:poll()` (replace cooler and market when it returns a state); every `POLL_EVERY` build a `Snap` from `Fishing` and `World` and call `flow:poll`; `FishTap.update(dt, rod_out or holding)`; on a `View` change update the card and the keep prompt (`Ui.prompt_on(fish, …)`); on a prompt press call `flow:keep()`; on `on_kept` call `store:write`. Log one line per event: `[reel] held <species> <model>`, `[reel] weighed <text> source=<source>`, `[reel] kept <text> cooler=<n>/<cap>`, `[reel] released`, `[reel] keep refused: <reason>`, `[reel] saved mode=<mode>`.
- [ ] **Step 6: Validate** with `validate-luau-scripts.py --strict --check`. Expected: 0 errors, 0 warnings.
- [ ] **Step 7: Commit.** `Catch card, keep or release, cooler screen and saves`.
- [ ] **Step 8: Round 2 with Yought** (see Test rounds). Compare each `[reel] weighed` line with the weight Yought reads off the game's card. Fix and repeat until it passes.
- [ ] **Step 9: Round 3 with Yought.** Fix and repeat until it passes.
- [ ] **Step 10: Commit** fixes with the round number in the message.

---

### Task 11: Sell points and sell screen, then Round 4

**Files:**
- Create: `scripts/lib/reel_leonida/data/sell_points.luau`, `game/buyers.luau`, `ui/sell_screen.luau`
- Modify: `scripts/reel_leonida.luau`
- Test: `tests/luau/sell_screen_test.luau`, `tests/luau/buyers_test.luau`

**Interfaces:**
- Consumes: `Sell.quote`, `Sell.commit`, `World.pay`, `World.model`, `Ui`, `Tuning.BUYER_NEAR`, `BUYER_FAR`, `FOCUS_GRACE`; VISE's `npc_director` for spawned buyers.
- Produces:
  - `SellPoints.list: { { id: string, kind: "bait_shop" | "fish_stand" | "fish_market" | "restaurant", name: string, x: number, y: number, z: number, buyer_mod: number, staff_model: string?, spawn: { model: string, heading: number }? } }`. `x, y, z` is where the buyer stands (blip position). Exactly one of `staff_model` and `spawn` is set.
  - `Buyers.new(points, deps): Buyers`, `buyers:tick(dt, player: string, in_mission: boolean)`, `buyers:point_for(ped: string): Point?`, `buyers:cleanup()`. `deps` carries the spawn and delete functions so the offline test can stand in for the game.
  - `SellScreen.rows(quote): { { text: string, enabled: boolean } }` the list's rows; `SellScreen.pick(row: number, quote): "all" | "leave" | number` what a picked row means (a number is the cooler index to sell).
  - `SellScreen.header(point, market: Market, wanted: { string }): (string, string)` title and body of the card shown while the list is open.
  - `SellScreen.result(paid: number?, err: string?): (string, string)` title and body for the card.

Decisions:
- **Buyers are people, and selling is our own row in the game's focus menu** (hold LT on a person): `SELL FISH` on the X button, beside that person's own rows. Tested in game on 2026-12-18. What was tried and dropped: a floating prompt at a door (looks wrong); a second floating prompt on shop staff (loses the button to the counter's own prompt); renaming the GREET row (the rename is game-wide, so people standing near a buyer showed it too, and it vanished whenever the game swapped GREET for another row).
- **Two kinds of buyer.** A `staff_model` buyer is someone the game already puts there: a focus target whose model matches and who stands within 15 m of the point. A `spawn` buyer is one the mod places with `npc_director` (`invincible`, `block_non_temp_events`, `behavior = "none"`, `snap_ground`) when the player comes within `BUYER_NEAR`, removes beyond `BUYER_FAR`, and puts back if pushed more than 0.5 m off the spot. Spawn models must be fixed-look models from the game's ped list: the `mixed` models change look on every spawn, and the model name VISE's examples use is not in this game.
- **First buyer:** the lure clerk at Chuck's Tackle & Shot, Key Lento. `kind = "bait_shop"`, `buyer_mod` 0.7, `staff_model = "0X76B312E007E2F9A3"`, at `-2144.89, -5538.42, 5.02` (read in game 2026-12-18). **Second:** The Rusty Anchor, Shoeless Keys, `kind = "restaurant"`, `buyer_mod` 0.9: the bartender as a `staff_model` buyer (`"0X3294430CA07D09DF"` at `-2258.32, -5268.49, 3.90`, read in game 2026-12-18). No separate buyer on the dock: from 0.3, a buyer near a dock also offers the fish in the boat box when the player's boat is moored close by (Yought's idea, 2026-12-18). In 0.1 the cooler is the only stock. **Third:** a fish market at 1.0, place not chosen. All buy every species. Boat buyers and locked buyers come with their releases.
- **The row.** While `Ui.focus_target` is a buyer, outside missions, the buyer has one row from `Ui.row_add(buyer, "SELL FISH")`. It is removed with `Ui.row_remove` `FOCUS_GRACE` seconds after the player stops facing that buyer, when the buyer changes, on a mission start and on unload. `Ui.row_pressed` opens the sell screen. Nobody else gets a row. The row does not depend on the person's own rows: when the game greys or swaps GREET (for DEFUSE, say) or drops TIP and ORDER, SELL FISH is still there, so a buyer always buys (seen in game 2026-12-18). Known wrinkle: on the bartender, GREET drew grey while our row was up and white without it; cosmetic, cause not found yet.
- **Blip name** is the row's `name` with the kind, e.g. `Fish Stand (buys fish)`. Blips are made once in play and remade if a save load removes them.
- **Top price sells at once.** On the SELL FISH press, for each water where this buyer is today's top buyer and the cooler holds such fish, `Sell.commit(..., only = water)` runs straight away and the card reads `SOLD`, `$612 for 5 freshwater fish · top price today`. No list for those. If fish of the other water remain, the list then opens with just them; if none remain, nothing more opens. This is how the game's own buyers treat goods at `HIGHEST`. They also pull the goods out of any vehicle parked close by; ours does the same from 0.3, when fish can be stored in a boat or vehicle (the sale, top price or not, also takes matching fish from storage near the buyer). In 0.1 the cooler is the only stock.
- **Sell screen** is the game's own list menu (`Ui.list_open`), not a pause-style page. Rows: `Sell all  $461`; one row per fish, `Permit 16 lb  $233` (whole pounds, rounded down like the game's card), which sells just that fish and then greys; last row `Leave`. Picking a fish leaves the list open; `Sell all` and `Leave` close it; when the last fish is sold `Sell all` greys. Above it a card (`Ui.card`) from `SellScreen.header`: title = point name, body `Saltwater HIGH · Freshwater HIGHEST · Wanted: Permit, Cobia`. This is the first step toward the look of the game's stolen-goods buyers (demand words per category and a haul total); a map info card like theirs is not something VISE documents, so it is research for later.
- **Row words are a budget.** VISE keeps every distinct row text until the game closes, 64 KiB in all, and lends at most 12 rows. So fish rows carry whole pounds, the list shows `Sell all`, the first 10 fish and `Leave`, and when `Ui.list_open` returns false the sale falls back to selling everything with the result card.
- **Result copy:** paid → `SOLD`, `$461 for 2 fish`. `"wallet"` → `NO SALE`, `The buyer can't pay right now. Your fish are still in the cooler.` `"empty"` → `NOTHING TO SELL`, `Your cooler is empty.`
- Every commit is followed by `store:write` and a log line `[reel] sold n=<n> total=<total> at=<id> balance=<balance>`.

- [ ] **Step 1: Write the failing tests** for `SellScreen.rows` (the three row kinds, with the amounts from Task 6's quote; 12 fish give 12 rows: `Sell all`, the first 10 fish, `Leave`), `SellScreen.pick` (first row `"all"`, last row `"leave"`, a fish row its cooler index), `SellScreen.header` (exact copy above), `SellScreen.result` (the three cases, exact copy), and `Buyers` in `tests/luau/buyers_test.luau`: `point_for` matches a staff model within 15 m and not at 16 m; matches the spawned ped and no other ped of the same model; a spawn buyer is asked for once at 59 m, not at 61 m, and deleted at 121 m; nothing is spawned in a mission; `cleanup` deletes every spawned ped.
- [ ] **Step 2: Run.** Expected: fails with `no module reel_leonida/ui/sell_screen`.
- [ ] **Step 3: Implement** `sell_points.luau`, `game/buyers.luau` and `sell_screen.luau`.
- [ ] **Step 4: Wire into `reel_leonida.luau`:** blips, buyers, the focus row, screen, commit, save.
- [ ] **Step 5: Run** the tests and the validator. Expected: pass, 0 errors.
- [ ] **Step 6: Commit.** `Sell points with blips, the sell screen and wallet payment`.
- [ ] **Step 7: Round 4 with Yought.** Check each `[reel] sold` total against the wallet change Yought reports. Fix and repeat until it passes.

---

### Task 12: Missions, reloads, compatibility, then Round 5

**Files:**
- Modify: `scripts/reel_leonida.luau`
- Test: `tests/luau/entry_test.luau` (runs the entry script against the stand-in `vise` with a scripted adapter)

**Interfaces:**
- Consumes: everything above; `vise.hot.keep` / `vise.hot.take`; `vise.on_unload`; `vise.version()`.

Behaviour to add and test:
- **Mission gate.** While `World.in_mission()` is true: no card, no keep prompt, no sell prompt, any open screen closes. Blips stay. Log `[reel] paused: mission` and `[reel] resumed` once per change.
- **Market day.** Each poll calls `market:advance(day)`; a change is saved.
- **Hot reload.** `vise.hot.keep` returns `{ flow = flow:snapshot() }`. On load, `vise.hot.take()` feeds `Flow.new`. Prompts, blips and the screen entry are remade on the first tick.
- **Unload.** `vise.on_unload` calls `Ui.close_all()` only when the reason is not `"shutdown"` (natives are unavailable then).
- **Compatibility line.** First tick logs `[reel] Reel Leonida 0.1.0 on VISE <version>, tested on VISE 0.9.0 / game 1.0.2.1`. A different VISE version adds `[reel] untested VISE version: expect rough edges`. Missing pieces each get one line and switch only their feature off: no `_ADD_CASH` → selling off; no blob API → `storage` mode; no `ui_kit` → cooler screen off.
- **Tick safety.** The whole tick body runs under `pcall`; an error logs once per distinct message and the next tick runs normally.

- [ ] **Step 1: Write the failing test** `entry_test.luau`: with a scripted adapter, (a) a held permit, a prompt press and a second press give one fish in `TEST.blob.payload`; (b) setting `in_mission` hides the card and a press does nothing; (c) a generation change swaps the cooler; (d) an adapter function that raises logs once and later ticks still run.
- [ ] **Step 2: Run.** Expected: (b), (c) and (d) fail.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** tests and validator. Expected: pass, 0 errors.
- [ ] **Step 5: Commit.** `Mission gate, hot reload, compatibility log and tick safety`.
- [ ] **Step 6: Round 5 with Yought.** Read the whole session's `[reel]` lines for errors. With fish-tap installed, this is also its long-session check (design §6.1).

---

### Task 13: Release 0.1.0, then Round 6

**Files:**
- Create: `CHANGELOG.md`, `mods.json`, `.github/workflows/luau-tests.yml`, `.github/workflows/release.yml`
- Modify: `README.md` (status, install, uninstall, controls, compatibility table, privacy and safety), `NOTICE.md`
- Delete: `scripts/reel_leonida_probe.luau`, `scripts/reel_leonida_tap_check.luau`

- [ ] **Step 1: `luau-tests.yml`:** on push and pull request, download the pinned `luau` CLI (version and SHA-256 as in `fish-tap.yml`) and run `python3 tests/luau/run.py`.
- [ ] **Step 2: `release.yml`:** on a `v*` tag, zip `scripts/reel_leonida.luau`, `scripts/lib/reel_leonida/`, `mods.json`, `README.md`, `LICENSE`, `NOTICE.md` as `reel-leonida-<version>.zip`, with `plugins/fish-tap.asi` from the existing job inside the zip, and attach it with its SHA-256. The zip never contains VISE's own `scripts/lib` files.
- [ ] **Step 3: `mods.json`** with schema `vise.mod_package.v1`, id `reel-leonida`, author `Yought`, `target_build` `1.0.2.1`, `requires_libs` listing the VISE libraries `game/ui.luau` loads, and the full file list (this is also the uninstall list).
- [ ] **Step 4: README.** Install: copy the zip's `scripts` and `plugins` folders into the runner's folder and restart the game. Uninstall: delete `scripts\reel_leonida.luau`, `scripts\lib\reel_leonida\` and `plugins\fish-tap.asi`; the fish stay in your saves and are ignored by the game. Say what 0.1 does and does not do, that fish-tap is required and what it does, the compatibility table (VISE 0.9.0 × 1.0.2.1 × tested), and the AmericasLauncher "Cool Start" warning (it wipes the build folder, mods included).
- [ ] **Step 5: Delete the two temporary scripts,** and add a README line telling Phase 0 testers to delete `fishing_scout.luau`.
- [ ] **Step 6: Run** tests and validator. Expected: pass, 0 errors.
- [ ] **Step 7: Commit, open the pull request,** and after review tag `v0.1.0-rc1`.
- [ ] **Step 8: Round 6 with Yought** from the rc zip. When it passes, tag `v0.1.0` and update the README status line.

---

## Guesses and open questions

Marked so nobody mistakes them for facts.

**Guesses, settled by Round 1:** that a held fish can be deleted cleanly; that a game prompt can show while a fish is held; that VISE's `ui_kit` is in the installed `scripts\lib`; that `vise.gameui.pause.row_add` can open our page (VISE's own library says the native row "has no selection callback", so this one is doubtful); that free-text blip names work; that the mission flag is reliable; that the story-save blob works on this setup.

**Settled in game on 2026-12-18 (buyer tests):** a ped can be spawned; the game's "who is the player facing" call finds shop staff; staff are matched by model and place, and that survives the game swapping the person for another with the same role; our own focus-menu row can be added to a person, named, pressed and removed, without disturbing their own rows. Also settled: the SELL FISH press can open the game's own list menu with our rows. Not yet tried: the row on a spawned buyer; a buyer's pose and animation for places with no staff; how the row shows with keyboard and mouse.

**Guesses, settled by play:** every number in `data/tuning.luau`; the six starting prices; the six species weight ranges (PR #2's placeholders); nearest-ounce rounding.

**Questions for Yought:**
1. **Estimated weights.** Answered 2026-12-18: fish-tap is required, so there is no scripts-only mode.
2. **Sell points.** Settled so far: Chuck's lure clerk and the Rusty Anchor's bartender. Still open: which fish market is the third buyer (face the person for a couple of seconds so the log reads their model and spot).
3. **Cooler size.** Answered 2026-12-18: 12 slots, any fish. Yought notes twelve 20 lb fish in a hand cooler is a stretch; a size limit that sends big fish to the boat's fish box is an idea for 0.3.
4. **Releasing from the cooler** is in (to free a slot). Say if you'd rather fish can only leave by selling.

**Out of scope for 0.1, on purpose:** the Leonida Fishing Club "Store" button on the game's own catch screen (it needs native hooks; revisit in 0.2), the carryable cooler prop and boat box (0.3), freshness, restaurant orders and contracts, per-buyer demand, the buyer map card, tiered or locked buyers, the phone market board, a settings file (0.2).
