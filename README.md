<img width="1774" height="887" alt="image" src="https://github.com/user-attachments/assets/4fe70684-de2a-4c06-b81f-ac4c874d2404" />

# Reel Leonida<img width="1254" height="1254" alt="image" src="https://github.com/user-attachments/assets/ad1e01bd-8191-42b1-8ff2-9512ea1c6dfd" />


Fishing overhaul mod for GTA VI story mode, runs on VISE / VODKA.

So the fishing in GTA VI is actually pretty good, but the game only lets you keep a fish during one mission, and after that it's all catch and release. I wanted to be able to keep what I catch, carry it around, put it in a cooler or the trunk, and go sell it to somebody, so that's what this mod is for the most part. Further out I want storage on boats, a catch log, a fish market where prices move around based on what you've been selling, and forecasts you can buy that tell you where the fish are gonna be. The idea is you start out fishing from shore and work your way up to the offshore stuff by actually fishing, rather than just buying everything with heist money.

I'm also trying to make all of it look like it's part of the game, so wherever I can I'm using the game's own stuff instead of floating text and custom menus. Fish get carried with the same carry the game uses for small animals, and selling goes through the normal interaction menu on NPCs.

> **Status: still in development, not playable yet, so there's nothing to install.** I'm working on 0.1 right now and testing in game as it goes. If you want to look around, the design is in [`docs/design`](docs/design/2026-12-18-fishing-mod-design.md), the 0.1 plan is in [`docs/plans`](docs/plans/), and the research is in [`research/`](research/). The [`fish-tap`](plugins/fish-tap/README.md) weight plugin is the only part that's finished and tested so far, and its weights match what the game's catch card shows.

## Why I'm making this

There's already a mod that lets you keep fish, but it comes with a setup `.exe` and a helper `.exe` that antivirus flagged, and I wasn't comfortable running that on my PC. So I figured I'd make one where there isn't anything like that to worry about:

- Installing is just copying files into your game folder, and uninstalling is deleting them. There's no installer or setup `.exe`.
- It doesn't go online at all.
- There's no extra program running next to the game, and it doesn't fake key presses.
- All of the source is here to read. The gameplay side is Luau scripts, and there's one native plugin (`fish-tap`) that gets the exact catch weight through VISE's native tracer. That plugin gets built from the source in this repo by a public GitHub build, so you can check it against what you download.
- It doesn't replace files from any other mod.

## What you need

- GTA VI, Xbox Series build 1.0.2.1, running under VODKA
- [VISE](https://github.com/letilav0/VISE)

That's the setup I'm testing on. It might work on other builds, I just haven't tried any.

## Roadmap

This is the rough plan, and it'll probably shift around some as I figure out what the game will and won't let me do.

| Release | Contents |
|---|---|
| 0.1 Keep & Sell | Keep or release, cooler, selling with map icons, basic shifting market, saves |
| 0.2 Polish | Game-matched UI, settings, compatibility checks |
| 0.3 Carry | Carryable cooler, boat fish box |
| 0.4 Catch log | Phone app: species collection and personal bests |
| 0.5 Forecast | Paid forecasts that put the fish where they say |
| 0.6 Career | Angler reputation and tiers, from shore to offshore |
| Later | Gear and lures, live bait, freshness, tides and seasons, legendary fish, trophy mounts, tournaments, warden and black-market dealer, catch photos, rod customization, boats and trawling |

## Credits

Made by **Yought ([OSRS-Yought](https://github.com/OSRS-Yought))** with **Claude by Anthropic**. To be upfront about it, the ideas, the decisions and all the in-game testing are me, and Claude writes most of the code, the research notes and the docs. The commits show which is which.

It also leans on a lot of work other people already did and shared, which is all listed out in [NOTICE.md](NOTICE.md):
- [Leonida Fishing Club](https://github.com/MrCloudy2/leonida-fishing-club) by MrCloudy2, for their public fishing research (weight formula, hotspots, species override, Store prompt)
- [VISE](https://github.com/letilav0/VISE) by letilav0, which is the runtime this runs on
- [GTA VI data dumps](https://github.com/DurtyFree/gta-vi-data-dumps) by DurtyFree, for the model names I use to tell which species is which

This is just a fan project and isn't affiliated with Rockstar Games or Take-Two Interactive.

## License

[MIT](LICENSE)
