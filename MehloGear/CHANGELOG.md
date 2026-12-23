# Changelog

## 0.8.0

- Pick any of your characters in the Gear window and you now see them in their saved gear, not only the one you are playing.
- Face, hair and skin are not shown for your other characters. They show only while you play that character.
- A character who uses two weapons shows both only while you play a character who can use two weapons. Otherwise you see the main-hand weapon.
- A character of the other sex from the one you are playing is not drawn. The window says "Log in to" and the character's full name instead. The same line shows while the game has not told the addon a character's race yet.

## 0.7.2

- The messages that ask you to log in on a character now show the full name, first and last, so characters who share a first name are easy to tell apart.
- A name with no last name saved no longer gets an extra space after it.
- A saved last name is no longer lost when the game does not send it during a scan. A renamed character does not keep the old last name.

## 0.7.1

- Fixed an error at login. When the game answered a request for item data at once, the gear scan could start itself over and over until the game stopped it, and some worn items could stay saved without their item level.
- Fixed an error when the game hides your stats or buff times. Mehlo Gear now keeps the last saved stats in that case.
- A gear slot you emptied while the addon was off no longer stays saved as worn.
- A saved item level is no longer lost when the game has not loaded the item yet.
- The Gear window no longer redraws over and over while the game loads item data.

## 0.7.0

- Weapons now get an upgrade verdict. The addon looked for the wrong word next to a weapon's speed, so it stayed silent on every weapon, and Mehlo Market could then say "sell to vendor" about a weapon that was an upgrade.
- When a weapon is an upgrade for the character you are playing and your skill with that weapon is 25 or more points below its cap, the tooltip adds an amber line such as "Your Two-Handed Maces skill is 12 of 95. You will miss more until it rises." It shows nothing when the game does not tell the addon your skill, for your other characters, or for an upgrade that needs a higher level.
- The reason line under an upgrade or not-an-upgrade verdict now says "Based on:" instead of "Your ruling:" where fewer than three guides agree on one stat order, and the Gear sheet's priority line says "Priority:" instead of "Priority (your ruling):". The order, the scores and the confidence word are unchanged.
- Mehlo Gear now tells Mehlo Market when it has no answer for a piece of gear it normally judges, so Market can say so. Nothing is saved for this.
- Mehlo Gear can now tell Mehlo Skills which of your characters a crafted piece of gear would be an upgrade for right now, so the recipe pane can say so. A bind on pickup piece is only judged for the character who crafts it. The next Mehlo Skills release shows it.

## 0.6.0

- The Gear sheet shows a Pull line above the sequence line when Mehlo Skills offers one, for example "Pull: Power Word: Shield", with the same grey "not yet checked in game" note. It shows only where three or more independent publishers name the pull step, and stays blank elsewhere. Without Mehlo Skills the sheet still shows the muted hint on the sequence line. The sheet is another 14 pixels taller for the new line, so the smallest window height grows by the same amount.

- The Gear sheet shows a sequence line under the priority line when Mehlo Skills is loaded: "Sequence: 1 Rend (keep up)  2 Mortal Strike ..." for your tree and level, up to five steps, with a grey "not yet checked in game" note. It shows only where three or more independent publishers agree, and stays blank where they do not. Without Mehlo Skills it shows a muted hint, "Enable Mehlo Skills for pull and sequence".
- If you picked a rotation build for a character in Mehlo Skills, the Gear sheet follows it: the build line adds "Showing the <build> build" and the priority and the sequence both describe that build.
- The sheet is 14 pixels taller to make room for the sequence line, so the smallest window height grows by the same amount.
- A stash upgrade from another character's bank now says when the bank was last scanned, for example "Bank Alt's bank seen 3 days ago", once that is a day or more. Characters whose bank has not been scanned with the new Mehlo Bags keep the old "last seen" note.

- The Gear window is now a character sheet. Under the name it shows the build with talent points per tree, for example "Arms 11 / Fury 0 / Protection 0", and "No talents yet" before the first point. A character must log in once with this version to show its build.
- A stats column sits beside the slots: base stats, melee, ranged, spell, defense and resistances, only the groups that apply to the class. The logged-in character shows live numbers; every other character shows the numbers saved at its last login, gear change, level up or talent change, with the date. A character not seen yet says "Log in to capture stats". Click a group title to fold it.
- Rates that a buff can change (crit, hit, dodge, parry, block, spell crit) and armor raised by a buff carry a star when a buff was active at capture.
- A priority line shows the stat order the guides agree on for the character's tree and level, for example "Priority: Hit > Spell Power > Crit"; ">" is an order and "=" is a tie, and those stats are highlighted in the stats column. Where only your own ruling exists (both Rogue rows and leveling Shadow, Arms, Retribution, Feral and Enhancement) it reads "Priority (your ruling)" and upgrade tooltips say "Your ruling" instead of "Sources agree". A tree with no agreement says "No agreed priority for <tree> yet".
- The window is larger by default (it needs room for the stats column).
- The Gear window resizes the way you expect: the model and the stats list grow with the window instead of leaving empty space, and the smallest the window can be is now measured from what it holds.
- The stats column has the game's own look: a title bar for each group with a small plus or minus arrow, faint stripes on every other row, and the game's regular font sizes. Click a title bar to fold the group, as before.
- The top of the sheet reads in one order: the name line is the largest, the talent build sits under it in muted text, and the item level is a small label under that.
- Haste is in the stats column, under Melee for melee classes and under Spell for casters. A character must log in once with this version to show it.
- Hover a slot on the Gear sheet to see when one of your other characters already holds a better item for it ("Better in your stash") or can craft one ("<name> can make"), with the materials counted across your characters. A slot glows green only when an upgrade you can wear now is waiting; an item that needs a higher level still shows in the hover text, marked "at <level>", but does not light the slot. Stash items rank above crafts when the gain is close, and old bank data shows how long ago the character was seen. It needs Mehlo Bags (and Mehlo Skills for crafts) loaded, and stays silent without them. A character must log in once with Mehlo Bags and once with this version to be counted.

## 0.5.0

- Rogues now get upgrade verdicts while leveling, weighted Crit, then Agility, then Attack Power and Strength. Only one guide ranks leveling stats for Rogues on Forever, so this order is our call.
- Shadow Priests, Arms Warriors, Retribution Paladins, Feral Druids and Enhancement Shamans now get upgrade verdicts while leveling, in the stat order of the Warcraft Tavern Forever leveling guides.

## 0.4.0

- Restoration Druids at level 60 now get upgrade verdicts. Balance and Feral Druids still have no agreed weights, so Gear stays quiet for them.
- Rogues at level 60 now get upgrade verdicts, weighted Hit, then Agility, then Crit. The guides don't agree on Rogue stats, so this order is our call; Gear stays quiet for Rogues below 60.
- When an item scores at least double what you wear in that slot, Gear now says "far better than your <slot>" instead of a large percent.

## 0.3.0

- Mehlo Gear now gives verdicts for every class it has stat weights for. Rogue and Druid have none yet, so Gear stays quiet for them, as it does for any talent tree or level range without agreed weights.
- Mehlo Gear now saves the zone each character was last in and shows it when you hover that character in the side column.
- Healing gear that adds both healing and damage (for example "Increases healing done by up to 20 and damage done by up to 7 for all magical spells and effects") is now judged instead of silenced.
- Mehlo Gear now judges when you have unspent talent points; a talent read only counts as old when it was taken at a lower level than your character has now.
- Unbound Bind on Equip items: when the item would be an upgrade now, or at a higher level, for another of your characters on the same server and faction, the tooltip adds one line naming up to two of them.
- Mehlo Gear now saves each character's faction (a character must log in once to be matched); same server is read from the character's saved id.
- Mehlo Gear exposes a read-only function so Mehlo Market can stay quiet on gear Mehlo Gear calls an upgrade.
- Mehlo Gear now updates the saved character level the moment you level up, so verdicts use your new level and any new armor type right away instead of after the next loading screen.
- A faction made only of spaces is treated as missing, so two characters with a blank faction are no longer matched as alts.
- Mehlo Gear now calls out gear your character cannot wear yet but will want at the level it needs: the line reads "Mehlo: upgrade at level N", and Mehlo Market stays quiet on it.

## 0.2.0

- The upgrade line now judges by your class and talent spec, with the stat weights built into the addon. Pawn is no longer used.
- The upgrade line now says how sure it is (high, medium or low confidence) and adds one grey line with the reason.
- An item with a stat or effect the addon cannot value (an unknown stat, a set bonus, a Use or Equip effect) is still judged, at low confidence, and the reason names what was ignored.
- It stays silent when it cannot judge at all: no talent read, a class not yet checked in game, items that have not loaded, weapons of a different speed.
- Every class ships switched off in this version, so no upgrade line shows until a class passes its in game checks.
- Item level never decides an upgrade.
- The upgrade line now judges the exact item shown, including its random suffix ("of the Monkey", "of Stamina"). When the shown item's link cannot be read, there is no verdict.
- The Gear window follows the Mehlo Bags layout: a wider character column showing name, (level) and (you), and a window you can resize from the bottom-right corner (right-click the corner to reset). Size and position are remembered.
- The character sheet sits centred in a taller window, with a 3D model of the character you are logged in as.

## 0.1.0

First release.

- Remembers every character's equipped gear with item levels.
- Shows gear as a character sheet of icons, with characters in a side column and the ammo slot included.
- Says whether a drop is an upgrade, through Pawn when it is installed, in one tooltip voice.
- Gives no verdict on items above the character's level, skips tools, and does not call off-hands upgrades beside a two-hander.
