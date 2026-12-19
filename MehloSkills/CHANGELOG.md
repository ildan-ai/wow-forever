# Changelog

## Unreleased

- The Professions tab now lists every recipe under its profession, learned recipes first and the ones you have not learned in grey. Pick a recipe to see what it makes, how hard it is for you, and the reagents it needs. Reagents are saved only for recipes you have learned. The recipes start folded away so a long list stays short, and the search box now finds recipes by name too.
- The recipe pane now shows where you stand. A recipe you know shows your skill, its colour and the skill where it turns grey. A recipe you have not learned shows your skill against the maximum and where it turns grey, with no guessed colour. It also lists what the recipe makes, the stations and tools it needs, and who else knows it.
- With Mehlo Bags installed, the pane shows every material with how many all your characters hold against what one craft needs, who holds it and where (bags, bank or mail), a note when a record is older than a day, who can make a missing material, and how many crafts you can make from your bags and with everyone's.
- Learned recipes are coloured by difficulty in the list and show how many you can make from your bags on the right. A new Can make now button on the Professions tab shows only the recipes you can make from your bags right now.
- The pane and the counts refresh by themselves when your bags, bank, mail or recipes change while the window is open. An entry without an icon now starts its title at the left edge.
- Open each profession window once on each character to save the new facts (materials, icon, grey skill, stations). Until then those characters show what they showed before. Recipes now take about 170 bytes each in your saved data.

## 0.6.0

- The MehloSkills_RotationFor answer now also lists the pull steps (for example Power Word: Shield before the pull) for a few class and level bands. A pull step is offered only when three or more independent publishers name that step itself. Where they do not, the answer carries an empty pull list. The answer keeps schema 1, so addons that ignore the new field keep working.

- Mehlo Skills now offers other addons a sourced rotation sequence through one global function, MehloSkills_RotationFor. A step is offered only for a class, tree and level band that three or more independent publishers agree on; where they do not agree it offers nothing. It still says "not yet checked in game" for every band, because none has been seen working in the game.

## 0.5.1

- Trainer rows and pet abilities now show their cost, range and description in the detail pane, like spells do. A trainer row gains them at your next visit to that trainer.
- The detail pane no longer shows "0 yd range" for melee and self spells.

## 0.5.0

- The Pets tab now lists the new pet ability ranks a pet trainer sells, with the level and price of each, after you visit one.
- A trainer visit with the window's filter set no longer forgets the skills it hides.

## 0.4.0

- A Pets tab shows each hunter pet and warlock minion, the abilities it knows, and what it can be taught next: Beast Training with its training point costs, or a demon trainer's grimoires.
- Visiting a pet trainer no longer replaces a hunter's class trainer list.
- Trainer lists no longer miss ranks the game was still loading when the window opened.

## 0.3.0

- Mehlo Skills now saves the zone each character was last in and shows it when you hover that character in the side column.
- Spell rows label the rank ("Rank 2 of 3"), trainer rows label rank and level, and profession rows label the skill ("Skill 150 of 225"), so no list row shows a bare number. The level moved to the detail pane for spell rows.

## 0.2.0

- Records each learned recipe's output item, reagents and difficulty and each character's faction (so Mehlo Market can say which character can use a reagent).
- Refreshes profession skill when it changes.
- Shows a "what to press" priority list for every class, by talent tree and level, taken only from steps that three or more WoW Forever guide publishers agree on. A tree or level with no agreement shows nothing. Feral Druids see the cat list in Cat Form and the bear list in Bear Form.

## 0.1.0

First release.

- Records every character's spells, the trainer's list from their last visit, and their professions with recipes, while you play.
- Spell book tabs with sort, grouping and closable groups.
- Shows ranks, next-rank costs and trainer groups, and answers what to train next.
- A Spells view that reads plainly: passive label, sort dropdown, no-match text and scrollbars.
- A redesigned window with a detail pane (icon, name, rank, school, level, cast time, range, description), short rank and level columns, a trainer total bar with coin icons, skill bars for professions, and a window you can resize in width and height (780 px minimum width, 870 px default), which remembers its size and position.
- The character list matches Mehlo Bags: class-colored name and surname, the level in parentheses and a (you) marker, in a wider list with taller rows. Hovering a character shows when they were last seen and how many spells are ready to train. Long names are clipped and the level is never cut off. Gaps between the list, the detail pane, the trainer bar and the priority strip are 8 px.
- A talent priority strip for the Spells view showing what to press for your talent build and level. Mage only for 0.1.0; data for other classes follow. Our own suggestions, written from the game's spell data. Community guides were used only to check facts.
- A settings checkbox (Blizzard Settings API) to hide the priority strip.
