# VISE issues to post (checked against v0.9.5)

Every entry was re-read in the VISE source at tag v0.9.5 (commit 5f08670) before it went in here, and none of them has an open or closed issue yet. Each one says which form to pick on GitHub, then gives the text for each box in the order the form asks for it.

Environment line to paste in every bug form:

```
Windows, GTA VI 1.0.2.1 PC, VODKA 0.8.1 runner, VISE v0.9.5 (5f08670), Luau scripts
```

---

## Issue 1 of 5 (Bug Report)

**Title**

```
[Bug]: vise.anim.pose.set can't find any ped from a script handle, it only ever passes the low half of the handle
```

**Component:** Core Runtime (core/)

**What happened?**

```
I was trying to use vise.anim.pose.set to drive some bones on a ped for a fishing mod I'm working on, and no matter what I pass it, it comes back false, "not_found", for the player and for an animal ped, and it doesn't matter if I give it the low half or the high half of the handle as hex.

I went digging and I think I found why, AnimPoseBridge::resolve_pose_state_thunk in core/src/core_dll.cpp calls the game's ped-from-handle function (RVA 0x0526E340) with {ped_id, 0}, so it only ever hands over 8 of the 16 bytes. On 1.0.2.1 both halves of a ped handle are non-zero, the low half is the same for every ped and the high half is the part that actually tells them apart (the player was lo 0x7d1e812e98333c04, hi 0x000200036b27118a, a fish ped was lo 0x7d1e812e98333c04, hi 0x000200716b27129f), so the lookup can never match a real handle.

https://github.com/letilav0/VISE/blob/5f08670876891d680828b344b8e0f765ee5199f9/core/src/core_dll.cpp#L2782-L2799

For now I got around it with a small native plugin that calls the same game function with the full 16-byte handle and hands the CPed address back to Luau, since pose.set takes a raw readable address as a fallback, and with that it works fine, but a plain Luau script has no way to get that address on its own, so I figured it was worth reporting.

What I'd expect is for pose.set and pose.clear to take the 16-byte handle the h natives return (or both halves), so you can just pass PLAYER::PLAYER_PED_ID() straight in. Same thing applies to c_clear_ped, it builds the same {ped, 0} lookup.
```

**Steps to reproduce**

```
1. In a Luau script, get the player ped with vise.native.call("PLAYER::PLAYER_PED_ID", "->h").
2. Call vise.anim.pose.set with the low half of that handle as a hex string (or the high half), any bone, any rotation.
3. It returns false, "not_found" every time, for the player and for spawned animal peds.
```

**Relevant output or vise.log** (leave empty)

---

## Issue 2 of 5 (Bug Report)

**Title**

```
[Bug]: vise.anim.pose.set treats a bone name as a bone index, so names never match and it still returns true
```

**Component:** Luau Runtime & Scripts (plugins/luau/, scripts/)

**What happened?**

```
Once I got pose.set to actually find a ped (see the other issue about the handle lookup), passing a bone by name like "skel_head" returns true and nothing moves at all, on the player and on an animal, so for a while I thought the whole thing just didn't work.

From what I can tell reading the source, read_pose_bone in plugins/luau/src/plugin.cpp turns the name into its JOAAT hash, which matches what the docs say ("Bone is a lowercase JOAAT32 name ("skel_r_upperarm") or a u32 hash" in sdk/luau/vise.d.luau), but then AnimPoseManager::apply_to_frame in core/src/anim_pose.cpp uses that value directly as an index into the skeleton, records[bone.bone], and quietly skips it when bone.bone >= count. Nothing in between maps a hash to an index, so a name basically never lands on a real bone and you don't get any error back.

https://github.com/letilav0/VISE/blob/5f08670876891d680828b344b8e0f765ee5199f9/plugins/luau/src/plugin.cpp#L5593-L5612
https://github.com/letilav0/VISE/blob/5f08670876891d680828b344b8e0f765ee5199f9/core/src/anim_pose.cpp#L429-L432
https://github.com/letilav0/VISE/blob/5f08670876891d680828b344b8e0f765ee5199f9/sdk/luau/vise.d.luau#L8246

Passing the bone's index as a number does work, I get the index from ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME and the bones move in game like you'd expect (player skel_head was index 218, a fish's skel_tail0 was 23), so that's what I'm doing for now.

It'd be great if names got resolved to an index per skeleton like the docs say, or if not, the docs just said it's an index, and either way it'd help a lot if pose.set returned an error when no bone actually matched instead of true.
```

**Steps to reproduce**

```
1. Get a ped pose.set can resolve (a raw CPed address works, see the handle lookup issue).
2. Call vise.anim.pose.set(ped, "skel_head", { rot = <any non-identity rotation>, additive = true }).
3. It returns true and the head doesn't move.
4. Call it again with the index from ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME(ped, "skel_head") as a number, and the head moves.
```

**Relevant output or vise.log** (leave empty)

---

## Issue 3 of 5 (SDK / Feature Proposal)

**Title**

```
[Proposal]: batch form of vise.anim.pose.set, one call per bone gets really slow
```

**Public C ABI impact:** Backwards-compatible minor addition (append-only)

**Motivation**

```
I'm using pose.set to give carried dead fish a bit of sway in the tail, and driving around 21 bones on one ped with one pose.set each per tick tanks the frame rate pretty hard, the log fills up with "perf hitch: severe 30000-90000us top vise-luau" every frame and it works out to roughly 2 ms a call under VODKA.

I haven't profiled it so take this with a grain of salt, but reading c_set_override in core/src/core_dll.cpp, every single call takes the bridge mutex, resolves the ped again under the fault guard (with the two is_readable_addr checks), and then republishes that ped's whole bone list through manager.set_override, so N bones ends up costing N resolves and N full republishes, which I'm guessing is where the time goes.

https://github.com/letilav0/VISE/blob/5f08670876891d680828b344b8e0f765ee5199f9/core/src/core_dll.cpp#L2887-L2980

Right now I'm working around it by only driving 4 bones a chain and 3 calls a tick, taking turns, with a 500 ms ttl, and that's fine for the most part but it's definitely a compromise.
```

**Proposed design**

```
Something like pose.set_many(ped, { [bone] = opts, ... }) that resolves the ped once and publishes once would solve it for me, or even just caching the resolved skeleton per ped for the tick so repeat calls don't pay for the lookup again. Either one should be an append-only addition, the existing pose.set could stay exactly how it is.
```

---

## Issue 4 of 5 (Bug Report)

**Title**

```
[Bug]: docs give three different signatures for ENTITY::DELETE_ENTITY / PED::DELETE_PED, only buf-> works
```

**Component:** Native Catalog & Profiles (profiles/)

**What happened?**

```
I spent a bit chasing this one so figured I'd flag it, the docs don't agree with each other on how to call ENTITY::DELETE_ENTITY and PED::DELETE_PED from Luau.

docs/natives-verified-1.0.2.1.md lists both as u64-> (the notes on those rows even say the native loads the handle through a pointer):
https://github.com/letilav0/VISE/blob/5f08670876891d680828b344b8e0f765ee5199f9/docs/natives-verified-1.0.2.1.md?plain=1#L164
https://github.com/letilav0/VISE/blob/5f08670876891d680828b344b8e0f765ee5199f9/docs/natives-verified-1.0.2.1.md?plain=1#L273

The on_unload cleanup examples in docs/luau-cookbook.md pass the handle by value with h->:
https://github.com/letilav0/VISE/blob/5f08670876891d680828b344b8e0f765ee5199f9/docs/luau-cookbook.md?plain=1#L569
https://github.com/letilav0/VISE/blob/5f08670876891d680828b344b8e0f765ee5199f9/docs/luau-cookbook.md?plain=1#L615

And the ped spawner example further down in the same cookbook, plus VISE's own scripts/lib/npc_director.luau and mission_flow.luau, pass a pointer to the 16-byte handle with buf-> and buffer.fromstring(handle), which is what actually works for me in game:
https://github.com/letilav0/VISE/blob/5f08670876891d680828b344b8e0f765ee5199f9/docs/luau-cookbook.md?plain=1#L1544
https://github.com/letilav0/VISE/blob/5f08670876891d680828b344b8e0f765ee5199f9/scripts/lib/npc_director.luau#L743-L746

The C++ side agrees with buf too, plugins/vise-menu/src/natives.hpp says DELETE_ENTITY takes an AlignedHandle* and zeroes 16 bytes. So I think the verified table and the two h-> examples just need updating to buf-> (with a 16-byte aligned buffer), since anyone copying the on_unload example is wrapping it in pcall and probably wouldn't notice if their peds never get deleted.
```

**Steps to reproduce**

```
1. Spawn a ped from Luau and keep its handle.
2. Call vise.native.call("ENTITY::DELETE_ENTITY", "u64->", ...) like the verified table says: the ped stays. (I didn't run the h-> version from the on_unload example, but per docs/natives-abi-1.1.md h goes in as two cells, lo and hi, and the native reads its first cell as a pointer, so I'd expect the same.)
3. Call vise.native.call("ENTITY::DELETE_ENTITY", "buf->", buffer.fromstring(handle)): the ped is deleted.
```

**Relevant output or vise.log** (leave empty)

---

## Issue 5 of 5 (Bug Report)

**Title**

```
[Bug]: docs say text labels are 255 bytes max, but the code allows 511
```

**Component:** Luau Runtime & Scripts (plugins/luau/, scripts/)

**What happened?**

```
Small docs thing, the Game Text Labels section of docs/luau-cookbook.md says VISE::_SET_TEXT_LABEL words are "1 to 255 bytes", but core/include/vise/text_labels.hpp has text_label_max = 511u, and TextLabelWords::keep checks against that, so I tried a 436-byte label from Luau and it shows up fine in game.

https://github.com/letilav0/VISE/blob/5f08670876891d680828b344b8e0f765ee5199f9/core/include/vise/text_labels.hpp#L67
https://github.com/letilav0/VISE/blob/5f08670876891d680828b344b8e0f765ee5199f9/docs/luau-cookbook.md?plain=1#L879

The _GET_TEXT_LABEL note right below it ("at most 255 bytes") might be out of date too, I didn't test that side, and docs/game-ui-framework.md repeats the 255 for labels in a couple of spots. I was planning my text around 255 for a while before I noticed, so I figured the docs should just say 511.
```

**Steps to reproduce**

```
1. Set a label from Luau with VISE::_SET_TEXT_LABEL using words longer than 255 bytes (I used 436).
2. Show that label in game, the full text shows, nothing is refused.
```

**Relevant output or vise.log** (leave empty)

---

## Not filed (for us, don't post this part)

- Docs-only change since our list: none of the five above changed between 0.9.1 and 0.9.5.
- Dropped from the "to confirm" list because they were never re-tested in game and can't be checked from the source alone: `vise.gameui.prompt` returning an id with no prompt showing, the GameUI.hint panel freezing input, and the pause-menu row that couldn't be selected. 0.9.5 did change pause-menu handling (it now honors a plugin's on_select return value for pause pass-through, VISE PR 376), so that last one may be fixed. If any of these comes up again on 0.9.5, we add it then.
