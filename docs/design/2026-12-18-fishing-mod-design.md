# Reel Leonida: Design

*Reel Leonida: fishing overhaul for GTA VI. Drafted 2026-12-18. Status: **approved by Yought, 2026-12-18.***

## 1. What this is and why

A from-scratch fishing mod for GTA VI story mode that turns fishing from a catch-and-release minigame into a whole fishing game: catch, keep, store, sell, collect, upgrade gear and boats, and chase fish with forecast tools. It is built over many releases. Each release is playable on its own.

**Why:** the base game only lets you keep a fish during one mission. The existing mod that adds keeping, Fishing Reimagined, ships a setup `.exe` and a helper `.exe` that antivirus engines flagged, and the author's own repo says not to run them. This mod gets the same features and more with nothing to distrust. It is readable, installed by copying files, and has no installer, no helper programs and no network access.

**Audience:** Yought first, then public. It is published as a public GitHub repo with source, and any compiled file is built from that source by a public GitHub build job.

## 2. Goals

- Keep fish you catch, store them, and sell them for weight-based prices.
- A **cooler you can carry**, set down and store like a stash bag, so you can bring one to freshwater spots. Kept fish survive saving and loading.
- **Fish storage on boats** (livewell / fish box), with capacity growing with the boat's outfitting.
- Use the game's real data wherever possible: real species, the game's own catch weight (to the ounce), and the game's own map icons and UI style.
- **In-universe (standing rule, Yought 2026-12-20):** names, brands, buyers, the app, text and mechanics all fit GTA VI's world and its satire. Rod and reel brands are our own parodies (the game has none), and the phone app is *Chum, by REEL*.
- **Data-driven:** species, prices, sell points, gear, lures and forecasts live in data files. Adding a fish is a new row, not new code.
- **Public-quality:** works on other people's setups, reports clear log messages when the VISE version or game build differs from what it was tested on, and uses a real license.

### Long-term goals (later releases)

- **Catch log app** ("fish-dex"): caught species show art, personal best weight, count and where and on what lure; uncaught species show as silhouettes with hints.
- **Forecast app:** you pay in the app for a forecast ("permit off the reef, next 2 hours"). It puts the game's own fishing-zone circle and fish icon on the map, and the mod **makes the forecast true** by creating a game fishing hotspot that spawns that species.
- **Gear:** different rods, real-world style setups, baits and lures, each mapped to the species they catch.
- **Boats:** buy and outfit boats for fishing (fish finder/radar, storage, rod holders), plus boat storage.
- An economy deep enough to play for its own sake.

## 3. Non-goals and anti-goals

**Non-goals (for now):** multiplayer/online, the PlayStation scene, replacing the game's fishing minigame itself (casting, fighting and reeling stay the game's).

**Anti-goals: these would make it a failure even if it technically works:**
- Anything that runs outside the game: installers, helper `.exe`s, background programs, network calls.
- Faking input (the keypress helper approach).
- Weights or species that disagree with what the game's own catch card shows.
- Breaking story missions or other mods. The mod stays out of missions and never replaces another mod's files.
- Copying Fishing Reimagined's code, art, layouts or price tables. Facts about how the game works are fair game; LikesMod's work is not.

## 4. Constraints

- Runs on the Xbox Series build **1.0.2.1** under **VODKA**, through **VISE** (Luau scripts plus native plugins). Tested on Yought's setup: VISE 0.9.0, AmericasLauncher, alongside Homestead, VI-Presence, Achievements and phone-kit.
- An official PC release (expected 2027 or later, unconfirmed) will need the game layer rewritten (§6.1).
- Claude cannot run the game. Every behavior is verified by Yought playing, with Claude reading `vise.log`. VISE hot-reloads scripts (`enable_luau_watch = true`), so many fixes land mid-session.
- License for everything we write: **MIT** (Claude's proposal; matches VISE). Third-party pieces keep their licenses.

## 4a. Builds on

**Option 1 chosen (Yought, 2026-12-18):** build our own VISE-native mod, reusing prior public research with credit, rather than contributing to or adopting another mod.

- **[Leonida Fishing Club](https://github.com/MrCloudy2/leonida-fishing-club)** by MrCloudy2 (MIT, early alpha, ViceHook-based). It has public research on the weight formula, the 35 species hotspots, hotspot species override (proven live), lure-size spawning, a native Store prompt on the catch screen, and story-wallet payment. We reuse its MIT research, tools and logic with its notice kept in `NOTICE.md`. **Not reused:** its `phone/` component (GPL-3.0, which would force our license), its modified ViceHook build (clashes with VISE setups), and its species and guide data tables (its notice withholds a license for that underlying data, so we re-derive them).
- **[DurtyFree's GTA VI data dumps](https://github.com/DurtyFree/gta-vi-data-dumps)**: the game's character model list. Species model IDs are the low 64 bits of MurmurHash3 x64-128 (seed 0) of the lowercased model name. All six species caught in Phase 0 match (e.g. `crf_permit_generic_m_00` → `0x8D8BB9C60CC63D76`), giving the full roster (~50 `crf_*` fish plus sharks, rays and eels) without catching them. Its README shows no license, so we derive our tables ourselves and ship only what we need, with credit.
- **VISE** by letilav0 (MIT): runtime, Luau API, UI kit, prompt helpers, native tracer.

We'll tell the Fishing Club maintainer what we're building, with credit, via an issue on their repo (after Yought okays posting).

## 5. What we already know (Phase 0 scouting, 2026-12-18)

A read-only logging script (`fishing_scout.luau`) ran through one session of real fishing.

- **The catch flow is fully observable from a plain script.** Rod in hand → hooked-fish state on → the line's tackle attaches to the fish (we get its handle mid-fight) → landed fish shows up as a *carried creature* → release ends the carry, and the fish still exists 1.5 m away.
- **The "keep" moment exists:** while the player holds the fish, the mod has the fish entity in hand. That is where a keep prompt goes, with no keypress helper.
- **Species are identifiable by model ID:**

| Species | Model ID |
|---|---|
| Spanish mackerel | `0xC70D3751ADB2F360` |
| Littlehead porgy | `0x4B600D7CC43F914B` |
| Stoplight parrotfish | `0x55583DCC6F7F4F4D` |
| Northern red snapper | `0x150551C453EA7AF1` |
| Permit | `0x8D8BB9C60CC63D76` |
| Cobia | `0x14DD6EE78894DBED` |

- **Lures are identifiable** by the tackle's model: small saltwater `0x90199B638F00EACB`, medium saltwater `0xBCB496219FFA23DF`, large `0xF60339BB710DD614`. Rod: `0x594426ED32AB3961`.
- **Weight is not on the fish entity.** Physics mass is a per-size-class constant (1.5 small, 10 cobia, 100 permit). Head-to-tail bone span tracked weight in order across three permits but varied with pose. A pose-independent bone-segment test is in place but unconfirmed.
- **The game reports weight in its own stats call.** At each catch its fishing script calls `STATS::_STAT_FISH_CAUGHT(fish, size-class hash, weight in lb)`. This is the exact number the catch card shows.
- **The game has the systems the later features need:** bait setting and swapping, fishing hotspots (add/remove, using a 56-byte zone description), carriable entities with carry types (the stash-bag system), and vehicle inventories.

Sample weights noted by Yought for checking: porgy 9 oz; parrotfish 1 lb 1 oz; snapper 5 lb 0 oz and 4 lb 5 oz; permit 16 lb 1 oz, 15 lb 12 oz, 14 lb 14 oz; cobia 13 lb 9 oz.

## 6. Approaches

### 6.1 How the mod talks to the game (decided)

| Approach | Trade-off |
|---|---|
| **A. Pure Luau scripts** | Nothing compiled, maximally trustworthy. But no exact weight, so the mod's weight would disagree with the game's card or be a guess. |
| **B. Luau core + one small optional native plugin** ✔ | Exact weight, species and size class from the game. Costs a compiled file and a C++ build, plus a native crash risk. |
| C. Custom native hooks (Fishing Reimagined's approach) | Exact data, but patches the game ourselves. More risk, more to distrust, more to break. |

**Chosen: B** (Yought, 2026-12-18). The plugin uses **VISE's official native tracer**: it filters on the fish-caught call, reads each hit and forwards species, size class and weight to Luau as a VISE event. It does not patch the game.

Conditions on the plugin:
- Optional. The mod is complete without it; the fallback is the bone-based estimate if proven, otherwise species-based weight rolls.
- It must show **no measurable FPS cost** and stay stable over a long session before release.
- It backs off politely if another tool is using the tracer.
- It is built from published source by a public GitHub build job, as one self-contained file.

**Game adapter (Claude's call):** every game interaction goes through one module (`game/`), with calls like "player's held fish", "pay player", "create hotspot". Nothing else calls game functions directly. When the official PC version arrives, that module is rewritten and the rest stays.

### 6.2 Keeping a fish

| Approach | Trade-off |
|---|---|
| **A. Our own keep prompt while the fish is held** ✔ | Works with what we've proven. Uses the game's prompt style (VISE prompt helpers). The fish entity is then removed and recorded. |
| B. Trigger the game's mission-only native keep | Native animation and feel, but unknown whether it can be triggered outside the mission. Needs a mission save or the Mission Moments Replay mod. |

**Plan:** ship A. Investigate B as an upgrade. Leonida Fishing Club has a prototype of a native Store prompt on the game's catch screen, which is a third route (adding Store beside Throw Back) and likely the best one. Study it first.

### 6.3 Forecasts

| Approach | Trade-off |
|---|---|
| A. Read the game's habitat rules from its files, forecast from them | Accurate but needs data mining first. Forecasts describe; they don't create. |
| **B. Forecast, then make it true with a game hotspot** ✔ (Yought's design) | The forecast is true by construction and uses the game's own zone circle and icon. Species override is already proven by Leonida Fishing Club, and hotspots also push weights to 75–100% of range, which makes a paid forecast genuinely worth paying for. |
| C. Forecast, then swap the hooked fish's species inside the zone | Fallback if the hotspot can't choose species. More visual risk at the hook moment. |

## 7. Design

### 7.1 Modules

```
scripts/fishing/
  game/        the only place that calls game functions (adapter)
  catch/       detects hooked / landed / held / released; reads species, lure, weight
  inventory/   individual fish records; containers (cooler, boat box, home)
  economy/     prices, selling, buying, forecast purchases
  ui/          catch card, cooler screen, sell screen, prompts; game-styled
  apps/        phone apps: catch log, forecast (later)
  persist/     save data (vise.storage), versioned
  data/        species, prices, sell points, lures, gear, containers (data files)
plugins/
  fish-tap/    optional native plugin (C++, VISE tracer)
```

### 7.2 Fish records

Each kept fish is an individual record: species, weight (oz), size class, lure used, location, in-game and real time, and whether the weight came from the game or was estimated. Records, quality and tournaments all build on this.

### 7.3 Containers

One container type, attached to different things:
- **Cooler**, carried in hand like a stash bag (game carry system), can be set down, picked up and stored at home. Capacity by model.
- **Boat fish box**, on a boat. Capacity by boat and outfitting. Persists when the boat is stored. We'll try hanging it on the game's vehicle inventory first, and fall back to our own tracking keyed to the boat.
- **Home storage**, at a safehouse or a Homestead home (later; coordinate with Homestead without touching its files).

### 7.4 Economy

**Price** = species base price × weight curve × buyer modifier × market multiplier × freshness (later). Payment goes through the game's own wallet. Forecasts cost money and act as a money sink.

**Shifting fish market (Yought).** Each species has a market multiplier, clamped to about 0.5×–2×:
- Selling floods the market: each fish sold pushes that species' multiplier down.
- Unsold species recover toward 1.0× over a few in-game days, so farming one species pays less over time and rotating species pays more.
- Each in-game day, a few species are "wanted" (restaurant orders, shortages) at a bonus. Rarer species come up less often but pay more.
- A market board at the fish market and in a phone app shows today's prices with up and down arrows, so trips can be planned before leaving.
- This ties to forecasts: species X is wanted, so you buy an X forecast, catch it and sell before the price shifts. That's the core money loop.

**Selling from where the fish are (Yought).**
- **Cooler fish** sell at land buyers: bait shops, fish stands, the fish market.
- **Boat fish-box fish** sell at buyers you can dock at (marinas, the fish house) straight from the boat, without hauling by hand.
- **Buyers differ.** Bait shops pay little but buy anything. The fish house buys in bulk at fair prices. Restaurants pay top prices for specific species at quality weights. Higher-tier buyers unlock with progression (§7.4a).
- **Every sell point has a map icon** (game blip) so players can find buyers, with the buyer type shown in the blip's name. Blips for locked buyers appear greyed or hidden until unlocked (builder's call).

### 7.4a Angler career (Yought)

You start as a new angler fishing from the shore in freshwater and work up to full-time offshore big-game fishing with a dedicated boat. **Money is never the gate.** GTA hands out millions from story missions, so progression is earned by fishing.

- **Angler reputation** comes only from fishing: new species, trophy weights, filled market orders and new waters. It can't be bought.
- **Each tier unlocks access** to gear, boats, waters and buyers. Unlocked items still cost money, so money matters but can't skip tiers.

| Tier | Waters | Gear and storage | Buyers |
|---|---|---|---|
| 1. Shore angler | Freshwater, piers, beaches | Basic rod, small lures, carryable cooler | Bait shops, fish stands |
| 2. Inshore | Flats, bays, near-shore reefs | Small boat, medium lures, livewell | Marina docks |
| 3. Offshore | Deep water, big game | Sport-fishing boat, large lures, trolling, bigger fish box | Fish house, restaurant orders |
| 4. Pro | Everything | Dedicated fishing vessel, fish finder, forecast discounts, max storage | Best buyers and orders |

### 7.4b More features (Yought approved 2026-12-18)

- **Freshness and ice.** Cooler fish lose quality over time unless iced (buy ice). A livewell keeps fish alive, and live fish sell at a premium.
- **Live bait.** Small catches can be used as bait for big species (e.g. pinfish for cobia), so small fish stay useful at every tier.
- **Tides, weather, moon and seasons.** These shift bite rates and species, and the forecast app shows them. Seasonal runs (e.g. a tarpon run) bring a species in force for a period.
- **Legendary fish.** One named, unique fish per region, found through clues and catchable once.
- **Trophy mounts.** A taxidermist mounts record fish to display at home. A Homestead tie-in is only possible with that mod's cooperation, never by touching its files.
- **Tournaments.** Timed marina events with an entry fee, heaviest bag wins, against visible NPC rival anglers, with a race-style group chat in the phone. Wins add reputation.
- **Rules and a warden.** Size and bag limits, and protected species (e.g. goliath grouper). Breaking rules can bring a fish-and-wildlife fine or heat, using the game's law system.
- **Black-market fish dealer.** A somewhat hidden buyer, found through clues or reputation rather than a map icon at first. Buys exotic, protected or illegal catches at a premium, with warden risk.
- **Catch photos.** Use the game's camera to attach a photo of your catch to its record in the catch log.
- **Gear wear.** Line snaps and rods wear; repair or replace at the tackle shop.
- **Night-only species** and **species-set rewards** (e.g. catch every grouper).
- **Rod customization (later).** A full rod upgrade system like the game's guns: swap parts, paint, decals. The game's weapon data classes the rod as a weapon (`weaponspec_sports_fishingrod_default`, weapon flag `IsFishingRod`), so the game's own weapon customization (tints, components, liveries) may partly apply. **Research early:** test whether rods accept weapon tints and components, and whether VISE's gun-shop item injection works for rods.

**Skipped:** charter-captain jobs (Yought).

Exact tiers, thresholds and unlocks are tuned in playtesting. **Trawling and nets** are planned for later (Yought). The game only simulates rod fishing, so a net haul would be modelled by the mod and needs its own design pass.

### 7.5 UI

Game-styled screens drawn by the mod (fonts, layout, colors and button prompts matching the game), using VISE's UI kit and the game's own prompt and list-menu helpers where they fit. **We do not hook the game's native menus** (that's what forces Brian's Boatworks to replace a core VISE file).

### 7.6 Safety rules

- Inactive during missions.
- Never writes into another mod's files or folders.
- Every game call is guarded. A failure logs once and disables that feature, and never crashes the game from Luau.
- Save data is versioned and migrated, never silently discarded.

## 8. Research still open

| Question | How we'll answer it |
|---|---|
| Exact weight, species and size class per catch | fish-tap plugin (tracer on `_STAT_FISH_CAUGHT`) |
| Plugin FPS cost and stability | Before/after measurement and a long session |
| Hotspot species override | **Proven by Leonida Fishing Club** (script session object; 5/5 and 23/23 live). Port their method to VISE and confirm |
| Weight formula | **Decoded by Leonida Fishing Club:** per-species range; 75–100% in the species hotspot, 50–90% at dawn/dusk, 0–50% otherwise. Confirm against the plugin's exact weights |
| Full species list and model IDs | **Solved:** MM3-64 of `crf_*` model names from the data dump; all six Phase 0 catches match |
| Native keep / Store prompt on the catch screen | **Prototyped by Leonida Fishing Club** (Store A next to Throw Back B). Study and port to VISE; keep our own prompt as fallback |
| Carry system for the cooler | Scout the stash bag's carry type and state; test carrying a cooler prop |
| Vehicle inventory for boat storage | Scout a boat's inventory capability |
| Do rods accept the game's weapon customization? | Try weapon tints and components on the rod; test VISE gun-shop item injection with the rod |

## 9. Release plan

*Updated 2026-12-20 (Yought) to match what 0.1 became in testing and the ideas since. Items marked* idea *are not decided.*

| Release | Contents | Test rounds (approx.) |
|---|---|---|
| 0.1 Keep & Sell | KEEP puts the fish in your hand with the game's own small-animal carry (giant fish excepted). One persistent cooler prop: native carry, set down, store and take out with the game's own clips. Fish with no cooler use the vehicle's native trunk storage, capacity per vehicle. SELL FISH row in bartenders' interaction menus (Rusty Anchor, Anakala Sam's, La Medusa, Cheeky Mutineer). Per-buyer Saltwater/Freshwater demand plus Wanted fish on the game's map location card, minimap icon on the best buyer for what you carry, auto-sell at HIGHEST. Thrown into water = released, no temperament loss; thrown on the ground keeps the game's loss. Saves. fish-tap plugin required | 4–6 |
| 0.2 Polish | Compatibility checks, settings, cleanup | 2–4 |
| 0.3 Storage & progression | Start with the trunk only and fast spoilage; the cooler is an unlock (*idea:* earned with fish, by catch records or drop-offs to an upgrade NPC, see below); free replacement cooler at the Ammu-Nation counter; ice; boat storage; giant fish (about 2.9 m and up) have no hold and go straight to the boat, sold at a counter; selling from vehicle and boat storage | 3–5 |
| 0.4 Chum, by REEL | Phone app by the in-game company REEL: Log (fish-dex, personal bests) and Feed. No map inside the app: choosing a species or spot opens the game's own map | — |
| 0.5 Forecast | ReelTime tab: paid forecasts with forced hotspots. Species backbone: habitats, spawning behaviour, forecasting and data-driven species tables, so a new fish is data plus a model | — |
| 0.6 Career | Angler reputation, tiers, tier-gated waters and buyers; rods and reels from our parody brands (Abu Gracias, Fugly Stix, Shibumi, St. Crux and others), sold at the Ammu-Nation counter; restaurant orders | — |
| later | Tournaments (a race-style group chat in the phone, visible NPC rival anglers; the game's Magna Carpa Series poster is a hook). New species with own models (snakehead, blue catfish first). Live bait, tides and seasons, boats and outfitting, legendary fish, trophy mounts, rules, warden and black-market dealer, catch photos, rod customization, trawling. *Ideas:* fish quality grades like the game's carcasses (Ruined/Good/Pristine, from correct bait or weight), a carriable tackle box for loadout, a boat delivery phone app and marine properties for boat storage, a second cooler | — |

**Upgrade chain (idea, Yought 2026-12-19).** Storage upgrades (cooler, more slots, ice, boat, boat storage) are earned with fish, e.g. "5 bass, 4 catfish, 1 shark". Two candidate designs: (A) counted from the player's per-species caught/sold records, or (B) fish dropped off with upgrade NPCs who keep a running count. Not decided; the per-species tally is kept in the save either way.

*Changed 2026-12-19 (Yought): cooking and grilling were cut. The game's health buffs are too generic for it to add anything. It was release 0.4, and the later releases moved up one.*

*Changed 2026-12-20: the pause-menu cooler screen is out (VISE's pause rows cannot be selected); the cooler is a physical prop. "0.3 Carry" became "0.3 Storage & progression" because the carryable cooler landed in 0.1.*

## 10. Repo and release

- Public GitHub repo, MIT license, README with plain install (copy files), uninstall (delete files), and what the mod does and does not do (no network, no installers).
- A GitHub build job compiles fish-tap from source and attaches it to releases with SHA-256 hashes.
- `CHANGELOG`, a compatibility table (VISE version × game build × tested), and a privacy and safety section.
- **Credit (Yought):** Reel Leonida is openly built with Claude (Anthropic). The README credits "Yought (OSRS-Yought), built with Claude by Anthropic". Commits Claude writes carry a `Co-Authored-By: Claude` trailer, and docs and research notes say where Claude did the work.

## 11. Claude's calls (for Yought to check)

- MIT license.
- Game adapter module boundary (§6.1) and the module layout (§7.1).
- Keep prompt approach A first (§6.2).
- Fish as individual records with weight stored in ounces.
- No native-menu hooking; game-styled custom screens instead.
- Mod inactive during missions.
- Name: **Reel Leonida** (Yought). Searchability comes from the repo description, topics and mod page title ("Reel Leonida – Fishing Overhaul for GTA VI").

## 12. Left to the builder

File formats for data tables, UI layout details, exact price numbers (balanced in testing), and the internals of each module, all within the rules above.
