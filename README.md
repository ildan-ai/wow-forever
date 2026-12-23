# Mehlo

Mellow addons for World of Warcraft: Forever, by Mehl.

- Download on CurseForge: [Mehlo Bags](https://www.curseforge.com/wow/addons/mehlo-bags), [Mehlo Fishing](https://www.curseforge.com/wow/addons/mehlo-fishing), [Mehlo Gear](https://www.curseforge.com/wow/addons/mehlo-gear), [Mehlo Market](https://www.curseforge.com/wow/addons/mehlo-market), [Mehlo Quests](https://www.curseforge.com/wow/addons/mehlo-quests), [Mehlo Skills](https://www.curseforge.com/wow/addons/mehlo-skills)
- Discord: https://discord.gg/UnXAyBVdT9
- Source: https://github.com/ildan-ai/wow-forever
- Report a problem: https://github.com/ildan-ai/wow-forever/issues
- Changelogs: [Mehlo Bags](https://github.com/ildan-ai/wow-forever/blob/main/MehloBags/CHANGELOG.md), [Mehlo Fishing](https://github.com/ildan-ai/wow-forever/blob/main/MehloFishing/CHANGELOG.md), [Mehlo Gear](https://github.com/ildan-ai/wow-forever/blob/main/MehloGear/CHANGELOG.md), [Mehlo Market](https://github.com/ildan-ai/wow-forever/blob/main/MehloMarket/CHANGELOG.md), [Mehlo Quests](https://github.com/ildan-ai/wow-forever/blob/main/MehloQuests/CHANGELOG.md), [Mehlo Skills](https://github.com/ildan-ai/wow-forever/blob/main/MehloSkills/CHANGELOG.md), [Mehlo Thanks](https://github.com/ildan-ai/wow-forever/blob/main/MehloThanks/CHANGELOG.md)

Mehlo goes with the flow. Each addon builds on the code Blizzard already ships for Forever and adds its extras in harmony with it:

- Blizzard's own frames, templates and art, so everything looks like the stock UI.
- Blizzard's public APIs and registration points (events, tooltip post-calls, key bindings, the addon compartment) instead of reimplementing what the game does.
- Never replace Blizzard's functions or frame scripts, and never call Blizzard's bag functions: that is what caused the "addon blocked" popup in Mehlo Bags before 0.4.0. Where no public registration point exists, an addon may listen after a Blizzard function runs (a secure post-hook). A Blizzard update should need little or no change here.

| Addon | What it does |
|---|---|
| Mehlo Bags | Every character's bags, bank, mail and gold in one window, and tooltip counts across characters. Open with a key binding, `/mbags`, or the minimap addon menu. |
| Mehlo Fishing | One key puts the pole on, casts and loots the bobber, with a catch log valued by Mehlo Market. It acts only on your key press and never in combat. |
| Mehlo Thanks | Thanks players outside your group who buff you, by name, with the /thank emote. Nothing to set up. |
| Mehlo Quests | Hovering a quest item in your bags shows its quest, your progress, the quest level and its quest log heading; Ctrl-click it to set a waypoint, or use the key binding. |
| Mehlo Gear | Remembers every character's equipped gear with item levels, and says whether a drop is an upgrade by your class and talent spec with built-in weights, and says how sure it is (high, medium or low confidence) with a one line reason. |
| Mehlo Skills | Every character's spells, the trainer's list from their last visit, and their professions with recipes, recorded while you play. |
| Mehlo Market | Hovering an item shows its vendor and auction prices and, with an enchanter around, its expected disenchant value, plus which one to pick. Read-only: it never buys, bids, posts or cancels. |

## Using the addons

### Mehlo Bags

Open with `/mbags`, the key binding "Toggle Mehlo Bags" (Options, Keybindings, AddOns), or the addon menu by the minimap. Pick a character on the left; tabs show All, Bags, Bank and Mail. Hover an item anywhere to see which characters hold it. Search box (try "linen"). Auto-Sort sorts the bags, or the bank when it is open. Drag the bottom right corner to resize; right-click it to fit the window to its contents. Settings (Options, AddOns, Mehlo Bags): "Open instead of default bags" (the bag keys, and opening a mailbox, vendor or bank, show Mehlo Bags for the character you are playing), "Show empty slots" and "Show keyring" (the keyring section in the Bags and All tabs). A character's bags, bank and mail are recorded when you play that character and visit the bank or mailbox.

![Mehlo Bags window with the character list, bags, reagent bag and keyring](docs/screenshots/mehlo-bags-window.png)

![Item tooltip with Mehlo Bags counts per character and Mehlo Market prices and advice](docs/screenshots/mehlo-bags-market-tooltip.png)

### Mehlo Fishing

Set the key under Key Bindings, "Mehlo Fishing", then press it to put the pole on, cast and loot the bobber. Open the window with `/mehlofishing`, or on the Lifetime tab with `/mehlofishing catches`. The window shows your Fishing skill, a Pole row and a Lure row with icons (which pole is on, which lure is on and about how long it has left, or a picker for the lure Apply will use), what the pole and lure add, then two tabs. "This session" counts the fish since the pole went on; a session ends when you change zone or go 30 minutes without a catch, and a pole swap does not end it. "Lifetime" counts every catch the addon saved for the character, by zone, with what each fish is worth now when Mehlo Market is installed. A double right-click option casts Fishing while the pole is on; a right-click on the bobber stays the game's own. There is no automatic recast: the next key press casts after you loot. Every setting changed while fishing is restored when the pole comes off. The window can be resized by the corner grip and remembers its size and place.

### Mehlo Gear

Open with `/mgear` or the addon menu by the minimap. Settings (Options, AddOns, Mehlo Gear): "Mark missing enchants" and "Show upgrade tooltip line". The upgrade line on item tooltips judges by your class and talent spec with weights built into the addon, and shows high, medium or low confidence with a grey reason line. It stays silent when it cannot judge (no talent read, or a talent tree or level range with no agreed stat weights).

![Mehlo Gear window showing another character in their saved gear, with each slot's item level](docs/screenshots/mehlo-gear-window.png)

### Mehlo Market

Tooltip lines, with a Scan prices button beside the auction house tabs to read the prices when the player clicks it, showing progress with a Cancel and a busy animation while waiting for the list. Prices come from the player's own scans; the market value needs a few visits on different days before it is confident. Open the window from the addon list by the minimap or with `/mehlomarket`; Escape or the X closes it and returns you to the game. It shows how old your prices are (hover for how many items have one), how many characters have known professions, and six checkboxes for the tooltip lines: "Vendor price", "Lowest buyout", "Market value", "Disenchant estimate", "Advice: vendor, auction or disenchant" and "Which of your characters needs it". The same settings are also under Options, AddOns, Mehlo Market. Read-only: it never buys, bids, posts or cancels.

![Item tooltip with Mehlo Market's lowest buyout, market value and advice](docs/screenshots/mehlo-bags-market-tooltip.png)

### Mehlo Quests

Hover a quest item in your bags to see its quest, your progress, the quest level and its quest log heading. Ctrl-click it to set a waypoint, or bind "Set waypoint for hovered quest item" (Options, Keybindings, AddOns) and press the key. Click Mehlo Quests in the addon menu by the minimap to set a waypoint for the last hovered quest item without a key.

![Quest item tooltip with its quest, progress, level and waypoint hint](docs/screenshots/mehlo-quests-tooltip.png)

### Mehlo Skills

Open with `/mskills` or the addon menu by the minimap. Spells with ranks, the trainer's list from your last visit (what to train next and its cost), professions with every recipe, your skill and its materials (with Mehlo Bags, also which character holds them and how many you can make now), and hunter pets and warlock minions with what they can be taught, per character. The Plan tab takes the professions you check on any of your characters and lists what to buy, send, craft and learn for the next skill points (the steps and prices need Mehlo Market, the holdings need Mehlo Bags).

![Mehlo Skills Spells view grouped by school with ranks and levels](docs/screenshots/mehlo-skills-spells.png)

![Mehlo Skills Professions view with a recipe's skill, materials and who holds them](docs/screenshots/mehlo-skills-professions.png)

![Mehlo Skills Plan view with the checked professions, the shopping list and what to send between characters](docs/screenshots/mehlo-skills-plan.png)

![Mehlo Skills Pets view with each minion's abilities and the grimoires to buy next](docs/screenshots/mehlo-skills-pets.png)

### Mehlo Thanks

Nothing to open or set up. When a player outside your group buffs you, your character thanks them by name with the /thank emote, at most once every 15 minutes per player. Group members and NPCs are not thanked. It adds nothing to chat besides the emote.

## Support

Open an issue at https://github.com/ildan-ai/wow-forever/issues. Say which addon and its version (shown in the game's AddOns list), what you did, and what you saw. If the game says an addon was blocked, type `/console taintLog 1`, repeat what you did, log out, and attach `Logs/taint.log` from the game folder. Or post in the #support forum on the Mehlo Discord (https://discord.gg/UnXAyBVdT9); posts there become GitHub issues automatically (see [docs/support-bot.md](docs/support-bot.md)).

## Install

Each addon is its own download. Install from its CurseForge page (links at the top), or copy its folder (for example `MehloBags`) into the `Interface/AddOns` folder of your World of Warcraft: Forever client, then restart the game or reload the UI. The addons do not depend on each other.

## Contributing

Issues and pull requests are welcome. Sign off each commit (`git commit -s`). Keep to the Mehlo rules at the top of this README: Blizzard's own frames and public APIs, and never replace Blizzard functions or frame scripts.

## Develop

`bash scripts/check.sh` compiles every file with luajit and runs the tests.

`bash scripts/package.sh MehloBags` builds that addon's CurseForge zip into the git-ignored `dist/` folder and never uploads. It needs bash 4.3 or newer (macOS ships an older one; `brew install bash`), git, zip and curl, and it downloads the pinned packager on first use and checks its hash. `bash scripts/check-packages.sh` builds every addon and checks each zip: one top folder, the `.toc`, `LICENSE` and `CHANGELOG.md` present, exactly the addon's tracked files and nothing from `tests/`, `scripts/` or another addon. It needs `unzip` as well.

## Release

One tag publishes one addon. Tags look like `MehloBags-v0.1.0`: the addon folder name, `-v`, and a version that must equal `## Version` in that addon's `.toc`. The tag must be on `main`.

To release an addon:

1. Raise `## Version` in the addon's `.toc` and add an entry to its `CHANGELOG.md`. Merge to `main`.
2. Tag the merge commit and push the tag: `git tag MehloBags-v0.2.0` then `git push origin MehloBags-v0.2.0`.
3. The `release` workflow packages only that addon, verifies the zip, and uploads it to that addon's CurseForge project. The game version comes from the `.toc` interface number (`16001` is client 1.60.1). It also posts that version's changelog entry to the Discord announcements channel.

One-time setup, done by the repository owner:

- Create one CurseForge project per addon and an API token.
- Repository secret `CF_API_KEY`: the CurseForge API token.
- Repository secret `DISCORD_ANNOUNCE_WEBHOOK`: the Discord webhook for the announcements channel.
- One repository variable per addon holding its numeric project id: `CF_PROJECT_ID_MEHLOBAGS`, `CF_PROJECT_ID_MEHLOGEAR`, `CF_PROJECT_ID_MEHLOMARKET`, `CF_PROJECT_ID_MEHLOQUESTS`, `CF_PROJECT_ID_MEHLOSKILLS`, `CF_PROJECT_ID_MEHLOTHANKS`. A new addon `Mehlo<Thing>` needs `CF_PROJECT_ID_MEHLO<THING>` (upper case) and no workflow change.

The workflow refuses to run when the tag does not match the `.toc` version, the addon folder is missing, the tag is not on `main`, the project id variable is empty, the version has no changelog entry, or the Discord webhook secret is missing. Nothing secret or numeric lives in the repository.

## License

MIT. See [LICENSE](LICENSE). Copyright 2026 ILDAN, LLC.

