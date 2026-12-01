# Changelog

## 0.2.0

- The upgrade line now judges by your class and talent spec, with the stat weights built into the addon. Pawn is no longer used.
- It stays silent when it cannot be sure: set pieces, items with extra effects, stats it does not know, weapons of a different speed, items that have not loaded yet, and any class not yet checked in game.
- Every class ships switched off in this version, so no upgrade line shows until a class passes its in game checks.
- Item level never decides an upgrade.

## 0.1.0

First release.

- Remembers every character's equipped gear with item levels.
- Shows gear as a character sheet of icons, with characters in a side column and the ammo slot included.
- Says whether a drop is an upgrade, through Pawn when it is installed, in one tooltip voice.
- Gives no verdict on items above the character's level, skips tools, and does not call off-hands upgrades beside a two-hander.
