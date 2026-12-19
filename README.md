# Reel Leonida

**Fishing overhaul for GTA VI story mode** (VISE / VODKA).

Keep, sell and cook your catch. Carry a cooler to the lake, store fish on your boat, work a fish market whose prices shift with what you sell, and buy forecasts that tell you where the fish will be. You start on the shore and work your way up to offshore big-game fishing by fishing, not by spending heist money.

> **Status: design stage, not playable yet.** There's nothing to install. The design is in [`docs/design`](docs/design/2026-12-18-fishing-mod-design.md) and early research is in [`research/`](research/). The first piece of code, the optional [`fish-tap`](plugins/fish-tap/README.md) weight plugin, is in the repo but has not been tested in the game yet.

## What it will and won't do

- **Copy files to install, delete them to uninstall.** No installer and no setup `.exe`.
- **No network access.** The mod never goes online.
- **No helper programs** running alongside the game, and no faked input.
- **Readable source.** Gameplay is Luau scripts. The one optional native plugin (exact catch weights through VISE's native tracer) is built from source in this repo by a public GitHub build, so you can check what you're running.
- **Leaves other mods alone.** It never replaces another mod's files.

## Requirements (planned)

- GTA VI, Xbox Series build 1.0.2.1, running under VODKA
- [VISE](https://github.com/letilav0/VISE)

## Roadmap

| Release | Contents |
|---|---|
| 0.1 Keep & Sell | Keep or release, cooler, selling with map icons, basic shifting market, saves |
| 0.2 Polish | Game-matched UI, settings, compatibility checks |
| 0.3 Carry | Carryable cooler, boat fish box |
| 0.4 Cook | Prep and cook fish for health buffs |
| 0.5 Catch log | Phone app: species collection and personal bests |
| 0.6 Forecast | Paid forecasts that put the fish where they say |
| 0.7 Career | Angler reputation and tiers, from shore to offshore |
| Later | Gear and lures, live bait, freshness, tides and seasons, legendary fish, trophy mounts, tournaments, warden and black-market dealer, catch photos, rod customization, boats and trawling |

## Credits

Made by **Yought ([OSRS-Yought](https://github.com/OSRS-Yought))**, built with **Claude by Anthropic**. Claude writes much of the code, research and docs. Commits and notes say where.

Builds on others' open work. See [NOTICE.md](NOTICE.md):
- [Leonida Fishing Club](https://github.com/MrCloudy2/leonida-fishing-club) by MrCloudy2: public fishing research (weight formula, hotspots, species override, Store prompt)
- [VISE](https://github.com/letilav0/VISE) by letilav0: the runtime this mod runs on
- [GTA VI data dumps](https://github.com/DurtyFree/gta-vi-data-dumps) by DurtyFree: model names used to identify species

Independent fan project. Not affiliated with Rockstar Games or Take-Two Interactive.

## License

[MIT](LICENSE)
