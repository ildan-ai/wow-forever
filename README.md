# Mehlo

Mellow addons for World of Warcraft: Forever, by Mehl.

Mehlo goes with the flow. Each addon builds on the code Blizzard already ships for Forever and adds its extras in harmony with it:

- Blizzard's own frames, templates and art, so everything looks like the stock UI.
- Blizzard's public APIs and registration points (events, tooltip post-calls, key bindings, the addon compartment) instead of reimplementing what the game does.
- Never replace or hook Blizzard's functions or frame scripts. That keeps the addons clear of "addon blocked" errors, and a Blizzard update should need little or no change here.

| Addon | What it does |
|---|---|
| Mehlo Bags | Every character's bags, bank, mail and gold in one window, and tooltip counts across characters. Open with a key binding, `/mbags`, or the minimap addon menu. |
| Mehlo Quests | Hovering a quest item in your bags shows its quest, your progress and the quest level, and a key binding sets a waypoint for that quest in TomTom or on Blizzard's map. |
| Mehlo Gear | Remembers every character's equipped gear with item levels, and says whether a drop is an upgrade, through Pawn when it is installed. |
| Mehlo Skills | Every character's spells, the trainer's list from their last visit, and their professions with recipes, recorded while you play. |
| Mehlo Market | Hovering an item shows its vendor and auction prices and, with an enchanter around, its expected disenchant value, plus which one to pick. Read-only: it never buys, bids, posts or cancels. |

## Install

Each addon is its own download. Install from its CurseForge page, or copy its folder (for example `MehloBags`) into the `Interface/AddOns` folder of your World of Warcraft: Forever client, then restart the game or reload the UI. The addons do not depend on each other.

## Develop

`bash scripts/check.sh` compiles every file with luajit and runs the tests.

`bash scripts/package.sh MehloBags` builds that addon's CurseForge zip into the git-ignored `dist/` folder and never uploads. It needs bash 4.3 or newer (macOS ships an older one; `brew install bash`), git, zip and curl, and it downloads the pinned packager on first use and checks its hash. `bash scripts/check-packages.sh` builds all five and checks each zip: one top folder, the `.toc`, `LICENSE` and `CHANGELOG.md` present, exactly the addon's tracked files and nothing from `tests/`, `scripts/` or another addon. It needs `unzip` as well.

## Release

One tag publishes one addon. Tags look like `MehloBags-v0.1.0`: the addon folder name, `-v`, and a version that must equal `## Version` in that addon's `.toc`. The tag must be on `main`.

To release an addon:

1. Raise `## Version` in the addon's `.toc` and add an entry to its `CHANGELOG.md`. Merge to `main`.
2. Tag the merge commit and push the tag: `git tag MehloBags-v0.2.0` then `git push origin MehloBags-v0.2.0`.
3. The `release` workflow packages only that addon, verifies the zip, and uploads it to that addon's CurseForge project. The game version comes from the `.toc` interface number (`16001` is client 1.60.1).

One-time setup, done by the repository owner:

- Create one CurseForge project per addon and an API token.
- Repository secret `CF_API_KEY`: the CurseForge API token.
- One repository variable per addon holding its numeric project id: `CF_PROJECT_ID_MEHLOBAGS`, `CF_PROJECT_ID_MEHLOGEAR`, `CF_PROJECT_ID_MEHLOMARKET`, `CF_PROJECT_ID_MEHLOQUESTS`, `CF_PROJECT_ID_MEHLOSKILLS`. A new addon `Mehlo<Thing>` needs `CF_PROJECT_ID_MEHLO<THING>` (upper case) and no workflow change.

The workflow refuses to run when the tag does not match the `.toc` version, the addon folder is missing, the tag is not on `main`, or the project id variable is empty. Nothing secret or numeric lives in the repository.

The code is MIT licensed, see `LICENSE`.

