# 0.1 probe: Round 1 results

*Written by Claude (Anthropic) with Yought (OSRS-Yought). Session of 2026-12-18 (evening, Pacific time) on GTA VI 1.0.2.1 under VODKA with VISE, played on a controller. Evidence is `[reel-probe]` lines in that session's `vise.log` and Yought's screenshots and reports. The script is `scripts/reel_leonida_probe.luau`.*

Seven things 0.1 depends on had never been tried in the game (plan, Task 1). Answers:

| | Question | Answer | Evidence |
|---|---|---|---|
| P1 | Can a held fish be removed, and is the player left free? | **Yes** | `P1 RESULT: removed by step 1 (ENTITY::DELETE_ENTITY)`; six watch lines `fish_exists=false still_carrying=false rod_out=true`. Yought: the catch card closed, he could move and cast again. |
| P2 | Which prompt does Keep use? | **Neither reads a press; the look works** | See below. |
| P3 | Can the wallet be paid? | **Yes, with a caveat** | `resolve VISE::_ADD_CASH: true`; adding 1 returned 1 and Yought saw $1 added on the HUD. A read with delta 0 returned 0 before and after. |
| P4 | Is story-save data available? | **Yes** | `save_get: generation=1 payload=nil`, `save_set(1) -> true`; second press read `payload=1` and wrote 2. Not yet checked across a quit and load (Round 3). |
| P5 | Do blips and free-text names work? | **Yes** | Both blips returned ids; screenshot of the map shows the name "Fish Stand (probe)" and a plain blip beside it. |
| P6 | How does the cooler screen open? | **`ui_kit` pause page: yes. Pause-menu row: added, selecting it not yet reported** | `P6 page opened`, `ui_kit: pause look on: ok`; screenshot shows the three info rows in the game's pause look. `pause.row_add` returned an id. |
| P7 | Mission flag and clock | **Yes in free roam; not yet pressed inside a mission** | `is_mission_active=false (nil) mission_flag=false (nil)`; `clock hour=3 minute=26 day_of_month=16 month=8 year=2019 day_of_week=1`. |

## P1: removing the fish

- `ENTITY::DELETE_ENTITY` and `PED::DELETE_PED` take a pointer to the handle. The working call is `vise.native.call("ENTITY::DELETE_ENTITY", "buf->", buffer.fromstring(handle))`. The plan's `"h->"` is wrong.
- `DELETE_ENTITY` alone removed the fish within half a second. `DELETE_PED` and making it a mission entity first were not needed.
- The carry ended by itself, the rod stayed out, and the game's catch card closed.

`Fishing.remove_fish` (Task 2) uses `DELETE_ENTITY` with `"buf->"` and checks `DOES_ENTITY_EXIST` afterwards.

## P2: the Keep button

- **Prompt A**, `require("prompt_helpers").on(fish, "KEEP")`, is drawn by the game **inside its own catch card**, as a `KEEP` line above `THROW BACK`, with the right button glyph for the device in use (A on a controller, Shift on the keyboard). It looks native.
- The game never reports that prompt as pressed while the card is up: `PLAYER::_GET_HAS_INTERACTION_BEEN_COMPLETED` stayed `false` through 14 controller A presses and a Shift press (`P2 state (pad A just pressed): A completed=false/exists=true`).
- **Prompt B**, `vise.gameui.prompt("KEEP")`, returned an id but the prompt did not exist (`B raw=false/exists=false`) and nothing more was drawn.
- Pressing A on the card does nothing else in the base game: the fish stayed in hand through all 14 presses.

**Decision for 0.1:** keep prompt A for the look, and read the button it shows directly: `vise.input.pad_just_pressed("A")` or `vise.input.just_pressed("SHIFT")` while a caught fish is held and the prompt exists. Tried the same session: `P2 KEEP read directly from pad A`, then the P1 removal ran cleanly. This is a read of real input, not faked input (design §3). The glyph the game draws for other controller types and for remapped keys is not checked yet.

## P3: the wallet

`VISE::_ADD_CASH` (`"u32,i64->i64"`, wallet `0x96F2DE61`) is present and a +1 landed on the HUD. But the delta-0 read gave 0 before and after, and the add returned 1, so the returned number is not the HUD total here. VISE's docs say an empty bucket reads 0 and that the HUD shows the wallet and bank together, so the likely reading is that this player's cash sat in another bucket and the wallet bucket was empty; the second 0 is not explained. **For 0.1:** `World.pay` treats any answer of 0 or more as success and −1 as failure, and nothing in the mod shows or depends on the returned balance. Round 4 checks the HUD total moves by exactly the quoted amount.

## Other findings from the session

- **F keys are not free on this setup.** VODKA uses F5 (on-foot mode), F6 (cursor lock), F7 (first person) and F8; VISE uses F2, F4 and Insert; overlays use F9 and F10. The probe moved to the number pad. The mod itself should not need a keyboard key at all.
- **fish-tap was blocked by another tracer user.** The research recorder `interact-tap.asi` held VISE's tracer, so fish-tap reported `busy (tracer_in_use)` and weights fell back to estimates that did not match the card (3 lb 3 oz against 1 lb 4 oz). The recorder was moved out of `plugins`. The mod must say so on screen when fish-tap is present but cannot read, rather than quietly estimating.
- **A new species.** Yellowtail snapper, model `0x16F688DD327AB1AF`. With fish-tap blocked and the model unknown, it got no Keep line. Added to `data/species.luau` (model name guessed from the pattern).
- **The carried model alone is not enough** to call something a fish (seen before). The probe accepted a carried ped only when fish-tap reported it as a catch or its model was a known species; the mod keeps that rule.

## Still open

1. P6: what selecting the "Reel Leonida" pause-menu row does (VISE's docs say it opens an alert page; there is no callback).
2. P7: the mission flag while a mission is running.
3. P3: why the delta-0 wallet read is 0.
