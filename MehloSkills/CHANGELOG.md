# Changelog

## 0.11.0

- Ask another of your characters for items with one button on the Plan tab or a recipe page.
- That character gets a pop-up at login with the steps, and the request stays at the top of the Plan tab.
- At a mailbox, "Fill this mail" enters the name and the items, never more than you asked for. You press Send.
- The asking character is told what was sent, or that it was declined.
- The Fish plan now covers Fishing 1 to 300 and Cooking to 300: where to stand, what bait to buy, what you catch and what comes next.
- It is one screen: what to do now, the cooking steps, and every stop in one table with its zone level. Zones above your level show in red.
- Your own catches show beside the shares, and replace them after 30 catches in a zone.
- No more "unknown" or "Classic" tags, and the Fishing bar now tells you where to stand.
- The Plan tab now has steps for the Enchanting, Blacksmithing, Leatherworking and Engineering gaps, including enchants.
- Mining, Herbalism and Skinning show what to gather and where. Herbalism and Skinning can now be picked in the plan. They never add to your shopping list.
- Some steps say where the formula is sold or that the recipe comes from a quest.
- A saved last name is no longer lost when the game does not send it during a scan. A renamed character does not keep the old last name.

## 0.10.1

- The "spends less overall" total now counts materials you already hold only once, so it no longer promises more than taking every cheaper way would save.
- Each step in the plan now shows its own cheaper way, also when another profession has already reached its goal.

## 0.10.0

- New Fish plan tab, after Plan. For the character selected at the left it names the next fishing stop for its Fishing skill, what to cook from the fish you carry, what to learn at the next rank, and what the cooking run will cost. Every zone, skill range, recipe and fish share comes from the guide data in the addon or from your own saved catches. Anything the guide does not say is shown as unknown.
- The first stop is shown with how many points it gives, about how many catches that takes, and whether your level fits the zone. Your own catches replace the Classic fish shares once a zone has 30 of them. "More" opens the other stops, a Barrens candidate that is not yet verified, the ranks after this one and the cost.
- The skill read for the character you are playing comes from the game, so the plan follows your skill as it rises.
- A new global function MehloSkills_FishPlanStop returns the current plan stop for the character you are playing. Mehlo Fishing shows it on its bar. MehloSkills_OpenFishPlan opens the window on the Fish plan tab.
- The Fish plan tab is drawn as a layout: a line with the character and both skills, a boxed fishing stop with a gold border when the guide band includes your skill, small coloured tags that name each source (guide, your data, Classic ref, unknown), numbered cooking steps, and under "More" a table of stops and the ranks after this one. It follows the window width.
- The character is named as in the list at the left, and the Nightcrawler line now says how many to use and how many to keep.
- Prices under a copper or between two coppers now show, rounded, so the Plan pane no longer fails on them.
- The cheaper-way advice now counts what the crafted items sell for.
- The Fish plan no longer errors when a fish costs less than 1 copper.
- The window lets go of the keyboard during a fight, so it no longer causes blocked-action errors.
- Looking at a linked, guild or NPC recipe list no longer saves those recipes as yours.
- A grimoire keeps its saved level while the game is still loading the item.
- A damaged save with no character level no longer raises an error.
- The cheaper-way advice no longer promises a saving on materials that an earlier step of your plan already makes.

## 0.9.0

- A new cheapest-way feature shows a cheaper recipe under each step when a known orange recipe spends ten percent less without losing more on resale than it saves. Hover the line to see the route's and alternative's spend.
- A new global function MehloSkills_DisenchantValueFor lets other addons read the expected disenchant value of an item when Market is installed.

## 0.8.0

- New Plan tab, after Pets. Pick how many skill points to plan (5, 10, 20 or 50) and tick the professions to work on. It lists, for all your characters together, what to buy, what to send, what to craft first, what to send after crafting and what to learn, so each skill point comes from a real recipe. Everything you hold is used once: when two plans want the same item, the first one in the list gets it and the other says so.
- Ticking a profession adds it at the end of the list and sets its goal: your skill right then plus the number you chose. The goal stays put while you craft, so the lists shrink as your skill rises and end at nothing when you get there. A reached profession stays ticked and says "reached", with a grey line telling you to pick a number, or untick and tick it, for a new goal. Choosing a number sets new goals for every ticked profession. Unticking and ticking again sets a new goal for that one. Your ticks, goals and the number are saved for the whole account. The first time, the professions of the character you are playing that have steps are ticked for you. The character selected at the left always shows all its professions, so that is how you add any character.
- A profession with no leveling steps stays grey and cannot be ticked. A skill range no checked route covers is shown in red as "no step in the route", and the plan does not guess one. Counts for crafts say "at least", because a yellow or green recipe gives fewer points.
- The prices come from Mehlo Market and the holdings from Mehlo Bags. A price older than three days is not used, and the item says "no price". A bank or mail box never recorded is named at the top, so you know to open it. Without Mehlo Market there are no leveling steps, and without Mehlo Bags the plan says holdings are not recorded yet and lists everything to buy.
- The Professions tab has a new layout. The list has a Recipe and a Can make column, "You know" stays open and "Not learned" is folded, and learned recipes are sorted orange, yellow, green, grey. The right side of each row says where the materials are: "2 from bags" in white, "1 with bank" or "1 with alts" in grey, or a dash when you cannot make it.
- The recipe pane now sits beside the list at about the same width. It shows the item's icon, how hard the recipe is, where it turns grey and what station it needs, then "Can make" from your bags, with your bank and mail, and with all characters.
- Each material has its icon, how many you need, and one line per character that holds it, in the character's class color, with where it sits (bags, bank, mail) and how old that record is. A Total line shows when more than one character has it. When everyone together is short, it says how many are short, who can make it, and what it costs to buy.
- A bank or mail box you never opened is never shown as zero. The pane says it is not recorded yet and how to record it.
- With Mehlo Gear it says which of your characters a crafted piece would be an upgrade for. With Mehlo Market it shows the leveling route and what the item sells for after the auction house cut. A line appears only when that addon knows the answer.
- The Can make now button is replaced by a box "Only what I can make, using" with a choice of my bags; my bags, bank and mail; or all characters. If you had Can make now switched on, it stays on and counts your bags.
- Hover a recipe or a material to see the item.

## 0.7.0

- The Professions tab now lists every recipe under its profession, learned recipes first, then a "Not learned" line and the rest in grey. Pick a recipe to see what it makes, how hard it is for you, and the reagents it needs. The recipes start folded away so a long list stays short, and the search box now finds recipes by name too.
- The recipe pane now shows where you stand. A recipe you know shows your skill, its color and the skill where it turns grey. A recipe you have not learned shows your skill against the maximum and where it turns grey, with no guessed color. It also lists what the recipe makes, the stations and tools it needs, and who else knows it.
- With Mehlo Bags installed, the pane shows every material with how many all your characters hold against what one craft needs, who holds it and where (bags, bank or mail), a note when a record is older than a day, who can make a missing material, and how many crafts you can make from your bags and with everyone's.
- Learned recipes are colored by difficulty in the list and show how many you can make from your bags on the right. A new Can make now button on the Professions tab shows only the recipes you can make from your bags right now.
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
