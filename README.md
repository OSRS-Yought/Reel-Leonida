# Reel Leonida

A fishing overhaul for GTA VI story mode. Runs on VISE / VODKA.

The fishing in GTA VI is good, but the game only lets you keep a fish during one mission. After that you catch it, look at it, and throw it back. I wanted the rest of it. Keep the fish, carry it, put it in a cooler or the trunk, and go sell it to somebody who wants fish.

That's where it starts. Later on there's cooking, boat storage, a catch log, a fish market with prices that move depending on what you've been selling, and forecasts you pay for that tell you where the fish will be. The idea is you start on the shore and work up to offshore big game by fishing, not by spending heist money.

I also want it to look like it belongs in the game. So no floating text and no made-up menus where I can avoid it. You carry fish the way the game carries small animals, and you sell through the game's own interaction menu.

> **Status: in development, not playable yet.** There's nothing to install right now. I'm building 0.1 and testing it in game as I go. The design is in [`docs/design`](docs/design/2026-12-18-fishing-mod-design.md), the 0.1 plan is in [`docs/plans`](docs/plans/), and the research is in [`research/`](research/). The [`fish-tap`](plugins/fish-tap/README.md) weight plugin is the one piece that's done and tested. Its weights match the game's catch card.

## Why another fishing mod

The other mod that lets you keep fish ships a setup `.exe` and a helper `.exe`, and antivirus flagged them. I didn't want to run that, so I'm not going to ask you to run something like it either. Here's the deal with this one:

- **You install it by copying files and uninstall it by deleting them.** No installer, no setup `.exe`.
- **It never goes online.**
- **Nothing runs next to the game**, and nothing fakes your key presses.
- **You can read all of it.** The gameplay is Luau scripts. There's one native plugin, `fish-tap`, which reads the exact catch weight through VISE's native tracer. It's built from the source in this repo by a public GitHub build, so you can check that what you download is what's here.
- **It leaves your other mods alone.** It never replaces another mod's files.

## What you'll need

- GTA VI, Xbox Series build 1.0.2.1, running under VODKA
- [VISE](https://github.com/letilav0/VISE)

That's what I test on. Other builds might work, I just haven't tried them.

## Roadmap

This is the plan, and it moves around as I find out what the game will and won't let me do.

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

Made by **Yought ([OSRS-Yought](https://github.com/OSRS-Yought))**, with **Claude by Anthropic**. I come up with what the mod should do, make the calls, and do all the testing in game. Claude writes most of the code, the research notes and the docs. The commits say who did what.

This also stands on other people's work. The details are in [NOTICE.md](NOTICE.md):
- [Leonida Fishing Club](https://github.com/MrCloudy2/leonida-fishing-club) by MrCloudy2, for the public fishing research (weight formula, hotspots, species override, Store prompt)
- [VISE](https://github.com/letilav0/VISE) by letilav0, the runtime this runs on
- [GTA VI data dumps](https://github.com/DurtyFree/gta-vi-data-dumps) by DurtyFree, for the model names I use to tell species apart

This is a fan project. It's not affiliated with Rockstar Games or Take-Two Interactive.

## License

[MIT](LICENSE)
