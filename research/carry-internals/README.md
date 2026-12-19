# How the game decides the way an animal is carried

*Research note for Reel Leonida. Read from a running game on 2026-12-19 (GTA VI 1.0.2.1, `game_scarlett_master.exe`, image size 184995840, under VODKA + VISE 0.9.0). All offsets are from the start of the game image and belong to this build only.*

## The question

A script-made fish given the game's "carrying flags" and killed becomes a real carriable carcass: the game offers PICK UP, names it, lets it be thrown, dropped and stowed in a trunk ([`../fish-as-carcass`](../fish-as-carcass)). But the game always slings it **over the shoulder like a deer**, a stowed fish cannot be taken out again, and handing it over with another carry style (`TASK::TASK_CARRIABLE`) is undone within a moment. An iguana made the same way is carried in one hand by the tail and comes back out of the trunk. What is different about the iguana?

## The answer

**The game has a table of animal models, each with its own carry, and no fish is in it.**

- `ENTITY::_GET_CURRENT_OPTIMAL_CARRY_CONFIG(entity, kind)` and every other place that needs an entity's carry go through one manager object (pointer at image+`0xAB7F988`) and one lookup function (image+`0xA35100`).
- The manager holds a sorted table per *kind*: kind 0 for props (455 models), kind 1 for animals and people (**161 models**), kind 2 empty. A row is `{ 64-bit model key, 32-bit carry config hash }`.
- The kind 1 table lists every land mammal, bird, reptile, amphibian and crab in the game (`crm_`, `crb_`, `crr_`, `cra_`, `crc_`): 97 different carries for 161 animals, so most animals have a carry made for them. The green iguana is there (`0xF5AFAB9D3DC3D199` → `0xF0B34B1B`). **Not one `crf_` (fish) model is.** Full list: [`animal-carry-table-1.0.2.1.txt`](animal-carry-table-1.0.2.1.txt).
- A model that is not in the table falls to a short rule list (three rules for kind 1). The last rule gives `0xC51A6018`: the shoulder carry (read as the catch-all for animals; its condition was not decoded). That is exactly what the native reported for the mackerel in game, and `0xF0B34B1B` is what it reported for the iguana.

So the shoulder carry is not a property of the fish, its flags or its size. Fish were simply never given a row. (Yought's hunch that fish-as-animals is unfinished content fits: everything else about a dead fish already works.)

## The lookup in detail

`0x3C31250` is the native. It resolves the entity, refuses `kind > 2`, and calls `0xA34EB0(manager, entity, kind)`, which:

1. takes the model key from `[[entity+0x20]+0x60]`;
2. calls the lookup `0xA35100(manager, &out, model key, kind, alt)`:
   - first a per-model map of item objects (pointer at manager+`0x128`, 135 rows, all props): if the model has one and its first 32-bit field is not zero, that is the config (a forced carry; the golf ball has one);
   - else the table for the kind, chosen by `0x3030380`: manager+`0x138` (kind 0), +`0x150` (kind 0, `alt` set; 2 rows), **+`0x168` (kind 1)**, +`0x180` (kind 2, empty). Each is `{ flag, pointer +8, 16-bit count +0x10, 16-bit capacity +0x12 }` with 16-byte rows, searched by binary search on the model key;
3. if nothing was found: for kind 0 and 1 a rule set from the map at manager+`0x1A8` (keys `0xEF2EBD69` and `0x04868622`): `{ default hash, rows pointer +8, count +0x10 }`, rows `{ config hash, condition object }`, first condition that holds wins (`0xA35080`, conditions run through `0x4E6E530`). For kind 1 the three rules give `0x000FB1C6`, `0x512CE4D6` (what a person gets) and `0xC51A6018`;
4. turns the hash into the config object through the map at manager+`0x8` (307 configs; `0xFF260`).

`0x13141A0(manager, entity)` is the general "carry for this entity" entry: it picks kind 1 for peds, kind 2 for a second class, kind 0 for the rest, and calls the same chain.

A scan of the whole image for relative references found: `0xA35100` is called from 16 places, `0xA34EB0` from 7, and the table chooser `0x3030380` only from `0xA35100` and one other function. So **the tables are not read anywhere else**: whoever answers at `0xA35100` decides the carry.

Model keys are MurmurHash3 x64-128 (low half) of the lower-case model name, so the tables can be named from the public model lists ([`names.py`](names.py)).

## What can change the answer

| Way | Verdict |
|---|---|
| A native | None found. The tables are loaded data; no script call adds a row. `TASK_CARRIABLE` with another config is accepted and then replaced by the table's answer. |
| VISE Luau | Can read memory (`vise.memory.read`), cannot write it. |
| A data file override (VISE's `vise-vfs`) | Probably the cleanest in the long run: the tables are parsed from a game data file. Not looked at: the game's files were not reachable from this session. |
| A plugin that adds rows to the table in memory | Possible (15 spare rows of capacity), but it writes into game-owned data. |
| **A plugin that hooks the lookup `0xA35100`** | **Chosen.** VISE has an official hook API with a byte check; nothing in the game's data is changed; no row limit. Built as [`plugins/fish-carry`](../../plugins/fish-carry). |

## Families of animal carries

All 307 carry settings objects were read (256 bytes each). Three hashes in a settings object
(at +0x24, +0x30 and +0x40) sort the 97 animal carries into families
(`animal-carry-families-1.0.2.1.txt`, made by `tables.py families`):

| Family | +0x24 / +0x30 / +0x40 | Carries | Animals | Look |
|---|---|---|---|---|
| hang | `0xB976E1FB` / `0x1310A2B5` / `0x1877DBFB` | 24 | iguana, snakes, ibis, ducks, rabbit, raccoon, cat, small dogs, chicken | One hand, hanging (seen: ibis held by the neck). |
| small | `0x0F34AB75` / `0x94F5AFBD` / `0xA58028A5` | 23 | frogs, mouse, rat, squirrel, songbirds, crabs, bat, coral snake | In the hand (guess from the animals; not seen). |
| underarm | `0x5FB3B931` / `0x23E631BE` / `0x8C66FA8B` | 18 | pelicans, herons, eagles, goose, turkey, swan | Under the arm (seen: pelican). |
| shoulder | +0x2C = `0xC36E78E0` | 24 | deer, big dogs, alligator, panther, coyote, goat | Over the shoulder. The generic answer a fish gets (`0xC51A6018`) has the same hashes as one deer carry. |
| mix | parts of two families | 8 | macaws, laughing gull, tern, hawk, falcon, cormorant, softshell turtle, gopher tortoise | Not seen. |

The three family names match the three shared animation folders
`gameplay@interaction_ped@carry@shared@dangle`, `@handheld` and `@underarm`; which hash is
which was not proven. What the families mean for fish (a plan, untested): small fish get a
"small" or "hang" carry, big fish an "underarm" one, and only the very biggest stay on the
shoulder, each by a row the fish-carry plugin answers.

Setting names: the hash of a carry setting is joaat of its lower-case name. 80 names were
found by guessing (`carry-setting-names-1.0.2.1.txt`): `item_med_box` (`0x0D46CA60`, the
two-hand box the cooler uses now), `item_med_tacklebox`, `item_med_6_pack_bottle`,
`duffle_bag_loot`, `item_sml_meat_chunk`, `loco_*` and so on. No animal carry name and not the
fish cooler's own (`0x2DF6A720`) were found. The fish cooler's own setting shares its +0x30
hash with the tackle box, so it is probably carried the same way as a tackle box.

## Shifting what is carried

Read 2026-12-19 from the game's own `data/ai/carrydata.#mt` (with openRAGE; field names in it are hashes) and checked against the running game.

- A carry config holds no positions. Its field at +0x1C is the key of an **animation set** (363 of them; the carry manager's second map, pointer at manager+0x20, 16-bit count at manager+0x28, rows `{u32 key, u32, pointer}`), or of a selector (74) that names a default set and an alternative.
- An animation-set object is `{vtable, u32 key at +8}` followed by **six slots of 0xD0 bytes** from +0x10. A slot starts with a clip hash; at slot+0x10 is a **position** (x, y, z, and a fourth float) in metres and at slot+0x20 a **rotation** (x, y, z, and a fourth) in degrees. Checked on four sets whose values are not zero: `0xDBFCABF5` (0, -0.1, 0.2 / 0, 0, 180 in slots 0 and 1), `0x860CA35A` (-0.05, -0.1, -0.35), `0xFB9ED9B9` (turn 0, 90, 90), `0x103C9CCD` (0, 0.3, 0): file and memory agree.
- The game's own data sets a position in 15 slots and a rotation in 3. Every big-animal (shoulder) carry has all zeros.
- The fish's default carry `0xC51A6018` is the white-tailed deer's carry `0x74C5B60D` in every animation field (set `0x86304320`). The other 23 shoulder carries each have their own set.
- In game (Yought's screenshots, a cobia): alligator = across the neck, arm out; Nile monitor = one shoulder, the other hand pushed through the body; **caiman = over the shoulder, hand on the tail**; **bobcat = over the shoulder, hand on the body**; **snapping turtle = a two-arm front carry** (the tail half droops); panther, deer, goat, sheep = hand at the chest holding nothing.
- `plugins/fish-carry` 0.0.2 can write a slot's position and rotation (`pose` event) and the pick test has keys for it. Whether the game picks the change up during a carry is the open question.

## Test waiting to be run

[`../fish-carry-pick`](../fish-carry-pick): a dead mackerel at your feet, Num 3 / Num 2 step through all 97 animal carries for it, Num 8 asks the game which carry it would use (it should name the current choice at once).

What to learn from it, in order:

1. Does the game's answer change (Num 8)? If yes the hook works.
2. Does the pick-up use it, and does it stay (no falling back to the shoulder)?
3. Which carries look right on a hand-sized fish? The list starts with one of each family (iguana = hang, rat = small, pelican = underarm).
4. Does the trunk give the fish back now?

## Tools in this folder

All read-only. The game is never changed by them.

| File | What it does |
|---|---|
| `mkpeek.py` | Writes `reel_leonida_peek.luau`, which copies chosen bytes of the running game (image offsets, pointer chains, or addresses) to `vise.log`. |
| `mkscan.py` | Writes the same script in scan form: walks the whole image and logs every relative reference to up to four targets (who calls this, who uses this global). |
| `readpeek.py` | Collects the logged bytes into `/tmp/peek` and lists holes. |
| `fn.py`, `disasm.py`, `around.py` | Disassemble a function, a range, or the code leading up to a call site (needs `capstone`). |
| `look.py`, `tables.py`, `names.py` | Read the dumped tables; name model keys from the DurtyFree data dumps (needs `mmh3`). |

Things learnt about VISE while doing this:

- `vise.memory.read` gives at most 4096 bytes a call.
- A script may log 16 lines a tick; more are dropped with a warning line. The peek script logs 12.
- A callback is stopped after 120000 loop steps; the scan does 20 blocks a tick.
- The image base changes with every game start (it is in the first lines of `vise.log`); the peek script takes it as an argument, a plugin gets it from `target_image`.

The raw byte dumps are not in the repository (they are pieces of the game). The two tables here are the derived facts.
