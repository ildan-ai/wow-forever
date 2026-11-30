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

## Develop

`bash scripts/check.sh` compiles every file with luajit and runs the tests.
