<img width="1774" height="887" alt="image" src="https://github.com/user-attachments/assets/4fe70684-de2a-4c06-b81f-ac4c874d2404" />

# <img width="140" align="middle" alt="image" src="https://github.com/user-attachments/assets/ad1e01bd-8191-42b1-8ff2-9512ea1c6dfd" /> Reel Leonida

Fishing overhaul mod for GTA VI story mode, runs on VISE / VODKA.

This is pretty much my take on what fishing should have been in GTA VI. The fishing itself is actually pretty good, but outside of one mission everything you catch goes right back in the water, so with this you get to keep what you catch, carry it around, put it in a cooler or your trunk, and go sell it to somebody. Further out I want storage on boats, a catch log, a fish market where prices move around based on what you've been selling, and forecasts you can buy that tell you where the fish are gonna be. The idea is you start out fishing from shore and work your way up to the offshore stuff by actually fishing, rather than just buying everything with heist money.

I'm also trying to make all of it look like it's part of the game, so wherever I can I'm using the game's own stuff instead of floating text and custom menus. Fish get carried with the same carry the game uses for small animals, and selling goes through the normal interaction menu on NPCs.

> **Status: still in development, not playable yet, so there's nothing to install.** I'm working on 0.1 right now and testing in game as it goes. If you want to look around, the design is in [`docs/design`](docs/design/2026-12-18-fishing-mod-design.md), the 0.1 plan is in [`docs/plans`](docs/plans/), and the research is in [`research/`](research/). The [`fish-tap`](plugins/fish-tap/README.md) weight plugin is the only part that's finished and tested so far, and its weights match what the game's catch card shows.

## What you need

- GTA VI, Xbox Series build 1.0.2.1, running under VODKA
- [VISE](https://github.com/letilav0/VISE)

That's the setup I'm testing on. It might work on other builds, I just haven't tried any.

Installing is just copying files into your game folder and uninstalling is deleting them, there's no installer or extra program running next to the game, it doesn't go online, and all of the source is here to read, including the one native plugin (`fish-tap`), which gets built from this repo by a public GitHub build so you can check it against what you download.

## Roadmap

<img width="1671" height="941" alt="72b926f3-3981-4790-80ef-7401286b4566" src="https://github.com/user-attachments/assets/b78443d8-59af-42ad-b31e-a5efe766785a" />

This is the rough plan, and it'll probably shift around some as I figure out what the game will and won't let me do. Anything marked *idea* isn't decided yet.

One rule for all of it: everything has to feel like it belongs in Leonida. Names, brands, buyers, the app, any text, and how things work should all fit the game's world and its satire.

| Release | Contents |
|---|---|
| 0.1 Keep & Sell | Keep a fish and it ends up in your hand, carried the way the game carries small animals. A real cooler you carry, set down and store fish in, with the game's own animations. Fish with no cooler go in your vehicle's trunk, and the space depends on the vehicle. You sell through a SELL FISH option on bartenders (Rusty Anchor, Anakala Sam's, La Medusa, Cheeky Mutineer). A buyer card on the map shows Saltwater/Freshwater demand and the Wanted fish, and a minimap icon marks the best buyer for what you're carrying. Throwing a fish in the water counts as releasing it, with no karma hit. Saves. Needs the fish-tap plugin |
| 0.2 Polish | Compatibility checks, settings, cleanup |
| 0.3 Storage & progression | You start with just the trunk and fish spoil fast. The cooler is an unlock (*idea:* earned with fish, either from your catch records or by dropping fish off with an upgrade NPC). Free replacement cooler at the Ammu-Nation counter, ice, boat storage, giant fish (about 2.9 m and up) stashed on the boat, selling straight from your vehicle |
| 0.4 Chum, by REEL | The phone app: Log (species collection and personal bests) and Feed. No map of its own, it uses the game's real map |
| 0.5 Forecast | The app's ReelTime tab: paid forecasts that put the fish where they say. Plus the backbone for fish: habitats, spawning, forecasting and species tables, so adding a fish later is just data and a model |
| 0.6 Career | Angler reputation and tiers, from shore to offshore. Rods and reels from in-world brands (Abu Gracias, Fugly Stix, Shibumi and more), sold at the Ammu-Nation counter |
| Later | Tournaments with a group chat like the street races and real NPC rival anglers. New species with their own models (snakehead and blue catfish first). Legendary fish, trophy mounts, warden and black-market dealer, catch photos, rod customization, boats and trawling. *Ideas:* fish quality like the game's animal carcasses, a tackle box you carry for your loadout, a boat delivery app and marine properties |

## Credits

Made by **Yought ([OSRS-Yought](https://github.com/OSRS-Yought))** with **Claude by Anthropic**. To be upfront about it, the ideas, the decisions and all the in-game testing are me, and Claude writes most of the code, the research notes and the docs. The commits show which is which.

It also leans on a lot of work other people already did and shared, which is all listed out in [NOTICE.md](NOTICE.md):
- [Leonida Fishing Club](https://github.com/MrCloudy2/leonida-fishing-club) by MrCloudy2, for their public fishing research (weight formula, hotspots, species override, Store prompt)
- [VISE](https://github.com/letilav0/VISE) by letilav0, which is the runtime this runs on
- [GTA VI data dumps](https://github.com/DurtyFree/gta-vi-data-dumps) by DurtyFree, for the model names I use to tell which species is which

This is just a fan project and isn't affiliated with Rockstar Games or Take-Two Interactive.

## License

[MIT](LICENSE)
