# Notices and attribution

Reel Leonida's own work is licensed under the [MIT license](LICENSE). Third-party work keeps its own terms. This file records what we use from others, where it comes from, and under what terms. It's updated whenever something is reused.

## Leonida Fishing Club

- Source: https://github.com/MrCloudy2/leonida-fishing-club by MrCloudy2 and contributors
- License: MIT (most of the repository). Its `phone/` component is **GPL-3.0-only** and is **not used** here.
- Used: published research and findings (fish weight formula, species hotspots, hotspot species override, native Store prompt, lure-size spawning) as references for our own VISE implementation.
- `scripts/lib/reel_leonida/catch/weight.luau` implements the published weight formula (range slice by hotspot and time of day) in our own code. No code or data tables were copied.
- Not used: the `phone/` component, its modified ViceHook build, and its species and guide data tables (that repository grants no license for the underlying data).
- Code copied or adapted from it in the future will be listed here with the upstream file, revision and our changes, and its full MIT notice will be included below.

## VISE

- Source: https://github.com/letilav0/VISE by letilav0 and contributors
- License: MIT
- Used: the runtime, Luau API and libraries, and native tracer. The `fish-tap` and `fish-carry` plugins are compiled against VISE's SDK and tracer headers (`sdk/include`, `core/include/vise/native_tracer.hpp`) at the revision in each plugin's `VISE_PIN`. The headers are fetched at build time and are not copied into this repository. The research recorder in `fish-carry` restates the layout of the tracer bridge's structs from `native_tracer.hpp` in its own source.

## GTA VI data dumps

- Source: https://github.com/DurtyFree/gta-vi-data-dumps by DurtyFree
- License: none stated
- Used: as a reference for the game's character model names, to identify fish species by hashing those names ourselves. No files from that repository are included.

## Game content

No game files, assets or archives are included or redistributed. Model and species identifiers are the minimum needed for the mod to recognize fish in the running game.

Reel Leonida is an independent fan project, not affiliated with Rockstar Games or Take-Two Interactive.
