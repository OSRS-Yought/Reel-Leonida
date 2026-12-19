# Recalibration (Cal's fishing trip and cookout): every game call

Recorded 2026-12-18 by Yought with the research recorder (`interact-tap` 0.0.4, "everything" mode)
while playing the story mission VISE lists as **Recalibration** (`hangoutpartnerkeyscookout`).
Each line is a game call the first time it was seen (`NEW`), or when it fired again after five
quiet seconds (`WOKE`), with the PC clock time, the first four argument cells and the result.
Calls that fired three seconds running were dropped as every-frame chatter, so a call missing
here is not proof the game never makes it.

Moments, by the PC clock (Pacific time), as reported by the player:

| Time | What happened |
| :--- | :--- |
| 22:14:43 | Fish caught (`STATS::_STAT_FISH_CAUGHT`) |
| about 22:14:48 to 22:14:56 | KEEP pressed; the character stows the fish in the iced cooler |
| about 22:15:50 | A second fish thrown back |
| about 22:17:56 | Docked |
| about 22:18:35 | Cal prepares the fish at the table (not the player) |
| 22:19:12 | Player opens the grill |
| 22:19:18 to 22:20:17 | Cooking (prompts FLIP, PRESS, FLOURISH), then served |

Not analysed yet.

## First read (2026-12-19)

The log keeps a call only the first time it fires or after 5 quiet seconds, and only
4 argument cells, so "not seen" is weak evidence. Readings marked (guess) are unproven.

**Catch card.** About 5 s after `STATS::_STAT_FISH_CAUGHT` the script registers one
standalone interaction with definition `0x1837D675`, gives it
`_SET_PLAYER_ACTION_PROMPT_LABEL(id, 0x92DBA4E7)` and an on-triggered callback, and
calls `EVENT::_EMIT_FISHING_EVENT(0xF47A5C99, ptr, 0xF)`. One prompt is registered,
not two, so the second button on the card is drawn by the engine.

**Fish 1 (22:14:43, kept).** Choice at 22:14:51: `SET_PED_AS_NO_LONGER_NEEDED`,
`SET_PED_KEEP_TASK`, `TASK_FLEE_COORD` on the fish, rod flag 8 cleared. 22:14:52
`ATTACH_ENTITY_TO_ENTITY` of object `…00C3…` to the boat. 22:14:56 `PED::DELETE_PED`,
rod flag `0x800`, and `TASK::START_TASK_ITEM_INTERACTION(aiGroup, 0x24475D5D, ptr…)`
on a freshly made AI group. So the keep ends with the script deleting the fish ped,
which is what the mod does. The stow animation is probably the item interaction
`0x24475D5D` (guess: the same hash also ran at 22:09:52, before any fishing).

**Fish 2 (22:15:36, thrown back).** Choice at 22:15:42: rod flag `0x20` set.
22:15:46 `CLEAR_PED_TASKS` + `TASK_FLEE_COORD` on the fish. The fish ped is deleted
only at 22:16:02 when the fishing stage ends.

**Carrying things.** The game makes props carriable with
`TASK::_REQUEST_CARRIABLE_CONFIG(config, ped)`, `_HAS_REQUESTED_CARRIABLE_CONFIG_LOADED`,
then `TASK::TASK_CARRIABLE(entity, config, carrier, ?, ?)` (7 cells; the last two
values are not recorded) with `ENTITY::_SET_ENTITY_CARRYING_FLAG(entity, flag, on)`.
Configs seen: `0x37698242` (body, with a carrier), `0x0D46CA60` (22:07:06, with a
carrier), `0xF381087C` (22:07:30, carrier 0, i.e. made carriable but not picked up),
`0x54715E90` (requested for the player 22:09:26 to 22:10:22). This is the same shape
as RDR2's carriable system, and it is the likely source of the ringed PICK UP prompt.

**Grill.** 22:19:03 item interaction `0xEB09CD40`, 22:19:05 `TASK_ENTER_ANIM_SCENE`
on the player, then `OBJECT::_SET_ENTITY_BURN_LEVEL(fillet, level, 1)` many times.
The FLIP / PRESS / FLOURISH prompts are not script-registered interactions in this log.

**Body recording 2.** The memory behind `_REGISTER_ENTITY_INTERACTION`'s two pointers
read back as all zeros (the recorder reads after the call; the script had cleared it),
so the settings of the LOOT / PICK UP prompts are still unknown.
