# Profession leveling steps used by Mehlo Market

Mehlo Market names a character who can use a reagent to level a profession. The steps live in `MehloMarket/Paths.lua`. Every step is a fact (a recipe, its reagent counts, a skill range), recorded by item id. No guide wording is copied.

Primary source: wow-professions.com, by owner ruling. A step ships only when at least one other independent source confirms the recipe and every reagent count. Checked for WoW Forever client 1.60.1.

Each step was checked on one pass against the primary route and then against the other listed sources, using each guide's own page and the Wowhead Forever spell database. The source codes on a step name the sources that confirmed its recipe and every reagent count. Skill ranges follow the primary route; other guides differ by up to 15 points, so the in-game difficulty check is a second guard on range edges.

## Source codes

- WP: https://www.wow-professions.com/forever/<profession>-leveling-guide
- WH: https://www.wowhead.com/forever/profession-leveling-guides/<profession>
- WHDB: https://www.wowhead.com/forever/spell=<spell id> (the spell database, one page per recipe)
- RB: https://rankedboost.com/world-of-warcraft/forever/professions/<profession>-leveling/
- CC: https://conquestcapped.com/guides/wow-forever/
- EX: https://expcarry.com/wow-forever-<profession>-guide
- LP: https://leprestore.com/
- AT: https://allthings.how/
- WT: https://warcrafttavern.com/forever/
- GS: https://grindnstrat.com/
- WG: https://wow.gg/
- MG: https://method.gg/
- WF: https://wowforever.be/tradeskills/forever/<profession>/

## Naming

Match items by id, never by name. In Forever, item 13445 is named "Elixir of Greater Defense" (taught by the recipe "Elixir of Superior Defense"), and item 8951 is named "Elixir of Defense".

## Steps

Line format: profession | skill from-to | recipe | output item id | reagent item id x count per craft | confirming sources besides WP. An enchant makes no item, so its fourth field is "spell <spell id>"; an enchant counts as known by spell id or recipe name.


### Alchemy

- Alchemy | 1-11 | Elixir of Minor Force | 247755 | 765x1 3371x1 | WH EX WHDB
- Alchemy | 11-56 | Elixir of Minor Defense | 5997 | 765x1 2447x1 3371x1 | WH RB CC WHDB
- Alchemy | 56-70 | Minor Mana Potion | 2455 | 785x1 2447x1 3371x1 | WH RB CC EX WHDB
- Alchemy | 70-90 | Elixir of Minor Fortitude | 2458 | 2449x2 2447x1 3371x1 | WH CC WHDB
- Alchemy | 90-120 | Elixir of Wisdom | 3383 | 785x1 2450x2 3371x1 | WH CC WHDB
- Alchemy | 120-130 | Lesser Mana Potion | 3385 | 785x1 3820x1 3371x1 | WH RB CC EX WHDB
- Alchemy | 130-150 | Fire Oil | 6371 | 6359x2 3371x1 | CC WHDB
- Alchemy | 150-166 | Elixir of Fire Power | 6373 | 6371x2 3356x1 3372x1 | CC WHDB
- Alchemy | 166-195 | Mana Potion | 3827 | 3820x1 3356x1 3372x1 | WH RB CC WHDB
- Alchemy | 195-235 | Nature Protection Potion | 6052 | 3357x1 3820x1 3372x1 | WHDB
- Alchemy | 235-250 | Elixir of Greater Intellect | 9179 | 8839x1 3358x1 8925x1 | CC WHDB
- Alchemy | 250-260 | Stonescale Oil | 13423 | 13422x1 3372x1 | CC WHDB
- Alchemy | 260-265 | Elixir of Greater Intellect | 9179 | 8839x1 3358x1 8925x1 | CC WHDB
- Alchemy | 265-300 | Elixir of Greater Defense | 13445 | 13423x2 8838x1 8925x1 | CC WHDB

### Blacksmithing

- Blacksmithing | 1-25 | Rough Sharpening Stone | 2862 | 2835x1 | WH RB CC WHDB
- Blacksmithing | 25-75 | Rough Grinding Stone | 3470 | 2835x2 | WH CC WHDB
- Blacksmithing | 75-84 | Coarse Grinding Stone | 3478 | 2836x2 | RB CC WHDB
- Blacksmithing | 84-95 | Rough Bronze Leggings | 2865 | 2841x6 | WH RB WHDB
- Blacksmithing | 95-100 | Patterned Bronze Bracers | 2868 | 2841x5 3478x2 | WH WHDB
- Blacksmithing | 100-115 | Heavy Grinding Stone | 3486 | 2838x3 | WHDB
- Blacksmithing | 115-126 | Patterned Bronze Bracers | 2868 | 2841x5 3478x2 | WH WHDB
- Blacksmithing | 126-136 | Silvered Bronze Boots | 3482 | 2841x6 2842x1 3478x2 | WHDB
- Blacksmithing | 136-140 | Silvered Bronze Gauntlets | 3483 | 2841x8 2842x1 3478x2 | RB WHDB
- Blacksmithing | 140-175 | Green Iron Bracers | 3835 | 3575x6 2605x1 | WH RB CC WHDB
- Blacksmithing | 175-180 | Solid Grinding Stone | 7966 | 7912x4 | WHDB
- Blacksmithing | 180-185 | Solid Sharpening Stone | 7964 | 7912x1 | WHDB
- Blacksmithing | 185-195 | Golden Scale Bracers | 6040 | 3859x5 3486x2 | WH RB WHDB
- Blacksmithing | 195-210 | Mithril Plate Pants | 7920 | 3860x12 | WH RB WHDB
- Blacksmithing | 210-215 | Heavy Mithril Axe | 7941 | 3860x12 3864x2 7966x1 4234x4 | CC WHDB
- Blacksmithing | 210-225 | Mithril Spurs | 7969 | 3860x4 7966x3 | RB WHDB
- Blacksmithing | 215-225 | Mithril Coif | 7931 | 3860x10 4338x6 | WH WHDB
- Blacksmithing | 225-235 | Dense Sharpening Stone | 12404 | 12365x1 | WHDB
- Blacksmithing | 235-240 | Big Black Mace | 7945 | 3860x16 7971x1 1210x4 7966x1 4304x2 | WH CC WHDB
- Blacksmithing | 235-245 | Mithril Spurs | 7969 | 3860x4 7966x3 | RB WHDB
- Blacksmithing | 240-245 | Imperial Plate Belt | 12424 | 12359x22 8170x6 7909x1 | WHDB
- Blacksmithing | 245-255 | Dazzling Mithril Rapier | 7944 | 3860x14 7909x1 1705x2 1206x2 7966x1 4338x2 | CC WHDB
- Blacksmithing | 245-255 | Runed Mithril Hammer | 7946 | 3860x18 7075x2 7966x1 4304x4 | CC WHDB
- Blacksmithing | 245-255 | Thorium Belt | 12406 | 12359x12 11186x4 | WHDB
- Blacksmithing | 245-255 | Thorium Bracers | 12408 | 12359x12 11184x4 | RB WHDB
- Blacksmithing | 255-270 | Imperial Plate Bracers | 12425 | 12359x20 7910x1 | WHDB
- Blacksmithing | 270-290 | Imperial Plate Boots | 12426 | 12359x34 7910x1 7909x1 | WHDB
- Blacksmithing | 270-290 | Radiant Boots | 12419 | 12359x14 7077x4 | WHDB
- Blacksmithing | 275-300 | Thorium Leggings | 12414 | 12359x26 11186x4 | RB WHDB
- Blacksmithing | 290-300 | Imperial Plate Leggings | 12429 | 12359x44 7910x2 | WHDB
- Blacksmithing | 290-300 | Radiant Leggings | 12420 | 12359x20 7077x4 | CC WHDB

### Cooking

- Cooking | 1-50 | Brilliant Smallfish | 6290 | 6291x1 | WH EX WHDB
- Cooking | 50-100 | Longjaw Mud Snapper | 4592 | 6289x1 | WH RB EX WHDB
- Cooking | 100-150 | Bristle Whisker Catfish | 4593 | 6308x1 | WH CC EX WHDB
- Cooking | 150-175 | Goblin Deviled Clams | 5527 | 5504x1 2692x1 | CC WHDB
- Cooking | 175-225 | Roast Raptor | 12210 | 12184x1 2692x1 | EX WHDB
- Cooking | 225-285 | Spotted Yellowtail | 6887 | 4603x1 | WH RB CC EX WHDB
- Cooking | 285-300 | Nightfin Soup | 13931 | 13759x1 159x1 | RB WHDB

### Enchanting

- Enchanting | 1-2 | Runed Copper Rod | 6218 | 6217x1 247786x1 | WH RB CC WHDB
- Enchanting | 2-21 | Enchant Bracer - Inferior Stamina | spell 7418 | 247786x1 | WT WHDB
- Enchanting | 21-70 | Enchant Chest - Inferior Stamina | spell 7420 | 10940x1 | WHDB
- Enchanting | 70-109 | Enchant Chest - Minor Absorption | spell 7426 | 10938x1 | WH WHDB
- Enchanting | 109-110 | Runed Silver Rod | 6339 | 6338x1 10940x3 10938x4 1210x1 | WH RB CC WHDB
- Enchanting | 110-125 | Greater Magic Wand | 11288 | 4470x1 10938x2 | WH WHDB
- Enchanting | 125-150 | Enchant 2H Weapon - Lesser Intellect | spell 7793 | 10938x4 | WHDB
- Enchanting | 150-151 | Runed Golden Rod | 11130 | 11128x1 5500x1 11082x1 11083x1 | WH RB CC WHDB
- Enchanting | 151-165 | Minor Mana Oil | 20745 | 11083x1 17034x2 3372x1 | WHDB
- Enchanting | 165-200 | Enchant Boots - Lesser Agility | spell 13637 | 11083x1 | WT WHDB
- Enchanting | 200-201 | Runed Truesilver Rod | 11145 | 11144x1 7971x1 11135x1 11137x1 | WH RB CC WHDB
- Enchanting | 201-220 | Lesser Wizard Oil | 20746 | 11137x1 17035x2 3372x1 | WHDB
- Enchanting | 220-225 | Enchant Cloak - Greater Defense | spell 13746 | 11137x1 | WH WHDB
- Enchanting | 225-250 | Enchant Gloves - Agility | spell 13815 | 11137x1 | WH WT WHDB
- Enchanting | 250-270 | Lesser Mana Oil | 20747 | 11176x1 8831x1 8925x1 | WH WHDB
- Enchanting | 270-275 | Enchant Shield - Greater Stamina | spell 20017 | 11176x6 | WH WHDB
- Enchanting | 275-295 | Wizard Oil | 20750 | 16204x3 4625x2 8925x1 | WHDB
- Enchanting | 295-299 | Enchant Shield - Greater Stamina | spell 20017 | 11176x6 | WH WHDB
- Enchanting | 299-300 | Runed Arcanite Rod | 16207 | 16206x1 13926x1 16204x10 16203x4 14343x4 14344x2 | WH WHDB

### Engineering

- Engineering | 1-35 | Rough Blasting Powder | 4357 | 2835x1 | WH CC
- Engineering | 35-56 | Handful of Copper Bolts | 4359 | 2840x1 | WH RB CC
- Engineering | 56-75 | Rough Copper Bomb | 4360 | 2840x1 4359x1 4357x2 2589x1 | WH CC WHDB
- Engineering | 75-95 | Coarse Blasting Powder | 4364 | 2836x1 | WH CC
- Engineering | 95-100 | Coarse Dynamite | 4365 | 4364x3 2589x1 | WH CC WHDB
- Engineering | 100-105 | Silver Contact | 4404 | 2842x1 | WH CC WHDB
- Engineering | 105-125 | Bronze Tube | 4371 | 2841x2 2880x1 | WH RB CC
- Engineering | 125-135 | Standard Scope | 4406 | 4371x1 1206x1 | WH CC WHDB
- Engineering | 135-150 | Heavy Blasting Powder | 4377 | 2838x1 | RB CC
- Engineering | 135-150 | Whirring Bronze Gizmo | 4375 | 2841x2 2592x1 | WH RB CC
- Engineering | 150-160 | Bronze Framework | 4382 | 2841x2 2319x1 2592x1 | WH RB CC
- Engineering | 160-175 | Explosive Sheep | 4384 | 4382x1 4375x1 4377x2 2592x2 | WH CC
- Engineering | 175-193 | Solid Blasting Powder | 10505 | 7912x2 | WH RB CC
- Engineering | 193-195 | Iron Grenade | 4390 | 3575x1 4377x1 4306x1 | WHDB
- Engineering | 195-200 | Mithril Tube | 10559 | 3860x3 | WH RB CC WHDB
- Engineering | 200-215 | Unstable Trigger | 10560 | 3860x1 4338x1 10505x1 | WH RB CC
- Engineering | 215-238 | Mithril Casing | 10561 | 3860x3 | WH RB CC
- Engineering | 238-250 | Hi-Explosive Bomb | 10562 | 10561x2 10560x1 10505x2 | WH RB CC
- Engineering | 250-260 | Dense Blasting Powder | 15992 | 12365x2 | WH CC WHDB
- Engineering | 260-286 | Thorium Widget | 15994 | 12359x3 14047x1 | WH RB CC WHDB
- Engineering | 286-300 | Thorium Tube | 16000 | 12359x6 | WH WHDB

### First Aid

- First Aid | 1-40 | Linen Bandage | 1251 | 2589x1 | WH CC WT EX WHDB
- First Aid | 40-80 | Heavy Linen Bandage | 2581 | 2589x2 | WH CC WT EX WHDB
- First Aid | 80-115 | Wool Bandage | 3530 | 2592x1 | WH CC WT EX WHDB
- First Aid | 115-150 | Heavy Wool Bandage | 3531 | 2592x2 | WH CC WT EX WHDB
- First Aid | 150-180 | Silk Bandage | 6450 | 4306x1 | WH CC WT MG WHDB
- First Aid | 180-210 | Heavy Silk Bandage | 6451 | 4306x2 | WH CC WT MG WHDB
- First Aid | 210-240 | Mageweave Bandage | 8544 | 4338x1 | WH CC WT MG WHDB
- First Aid | 240-260 | Heavy Mageweave Bandage | 8545 | 4338x2 | WH CC WT RB WHDB
- First Aid | 260-290 | Runecloth Bandage | 14529 | 14047x1 | WH CC WT RB WHDB
- First Aid | 290-300 | Heavy Runecloth Bandage | 14530 | 14047x2 | WH CC WT WG WHDB

### Leatherworking

- Leatherworking | 1-30 | Light Leather | 2318 | 2934x3 | WH WHDB
- Leatherworking | 30-40 | Cured Light Hide | 4231 | 783x1 4289x1 | WH RB LP EX
- Leatherworking | 40-70 | Embossed Leather Gloves | 4239 | 2318x3 2320x2 | WH RB LP EX WHDB
- Leatherworking | 70-80 | Embossed Leather Pants | 4242 | 4231x1 2318x6 2320x2 | CC AT WHDB
- Leatherworking | 80-95 | Cured Medium Hide | 4233 | 4232x1 4289x1 | RB LP WHDB
- Leatherworking | 95-105 | Fine Leather Belt | 4246 | 2318x6 2320x2 | WH LP WHDB
- Leatherworking | 105-125 | Dark Leather Belt | 4249 | 4246x1 4233x1 2321x2 4340x1 | WH LP WHDB
- Leatherworking | 125-130 | Heavy Leather | 4234 | 2319x5 | LP WHDB
- Leatherworking | 130-143 | Cured Heavy Hide | 4236 | 4235x1 4289x3 | WH RB LP WHDB
- Leatherworking | 143-150 | Hillman's Leather Gloves | 4247 | 2319x14 2321x4 | LP WHDB
- Leatherworking | 150-165 | Barbaric Shoulders | 5964 | 4234x8 4236x1 2321x2 | WH CC LP EX WHDB
- Leatherworking | 165-175 | Guardian Gloves | 5966 | 4234x4 4236x1 4291x1 | WH RB CC LP EX WHDB
- Leatherworking | 175-185 | Barbaric Harness | 5739 | 4234x14 2321x2 7071x1 | CC AT WHDB
- Leatherworking | 185-205 | Nightscape Headband | 8176 | 4304x5 4291x2 | RB LP EX WHDB
- Leatherworking | 205-235 | Nightscape Pants | 8193 | 4304x14 4291x4 | WH CC LP EX WHDB
- Leatherworking | 235-265 | Wicked Leather Gauntlets | 15083 | 8170x8 2325x1 14341x1 | WH LP AT WHDB
- Leatherworking | 265-270 | Runic Leather Headband | 15094 | 8170x14 14047x10 14341x1 | WHDB
- Leatherworking | 270-300 | Tooled Leather Bracers | 252557 | 8170x10 14341x1 6261x1 | WT WHDB

### Mining

- Mining | 1-65 | Copper Bar | 2840 | 2770x1 | WHDB
- Mining | 65-75 | Tin Bar | 3576 | 2771x1 | WHDB
- Mining | 75-105 | Bronze Bar | 2841 | 2840x1 3576x1 | WHDB
- Mining | 105-120 | Silver Bar | 2842 | 2775x1 | WHDB
- Mining | 125-138 | Iron Bar | 3575 | 2772x1 | WHDB
- Mining | 155-170 | Gold Bar | 3577 | 2776x1 | WHDB

### Tailoring

- Tailoring | 1-30 | Bolt of Linen Cloth | 2996 | 2589x2 | WH RB
- Tailoring | 30-55 | Linen Belt | 7026 | 2996x1 2320x1 | WH RB WHDB
- Tailoring | 55-80 | Bolt of Woolen Cloth | 2997 | 2592x3 | WH RB WHDB
- Tailoring | 80-95 | Woolen Cape | 2584 | 2997x1 2321x1 | WH RB WHDB
- Tailoring | 95-100 | Double-stitched Woolen Shoulders | 4314 | 2997x3 2321x2 | WH RB CC WHDB
- Tailoring | 100-120 | Bolt of Silk Cloth | 4305 | 4306x4 | WH RB WHDB
- Tailoring | 120-125 | Azure Silk Hood | 7048 | 4305x2 6260x2 2321x1 | WH CC WHDB
- Tailoring | 125-140 | Small Silk Pack | 4245 | 4305x3 4234x2 2321x3 | RB WHDB
- Tailoring | 140-150 | Bolt of Mageweave | 4339 | 4338x5 | WH RB WHDB
- Tailoring | 150-171 | Crimson Silk Vest | 7058 | 4305x4 2604x2 2321x2 | RB CC WHDB
- Tailoring | 171-185 | Crimson Silk Pantaloons | 7062 | 4305x4 2604x2 4291x2 | WHDB
- Tailoring | 185-200 | Black Mageweave Leggings | 9999 | 4339x2 4291x3 | CC WHDB
- Tailoring | 200-205 | Black Mageweave Shoulders | 10027 | 4339x3 8343x2 | WHDB
- Tailoring | 205-215 | Bolt of Runecloth | 14048 | 14047x5 | WH RB WHDB
- Tailoring | 215-225 | Red Mageweave Bag | 10051 | 4339x5 2604x2 8343x2 | WHDB
- Tailoring | 215-240 | Runecloth Belt | 13856 | 14048x3 14341x1 | WH RB CC WHDB
- Tailoring | 240-250 | Runecloth Gloves | 13863 | 14048x4 8170x4 14341x1 | RB WHDB
- Tailoring | 250-280 | Runecloth Cuffs | 254123 | 14048x5 14227x1 14341x1 | WH WHDB
- Tailoring | 280-300 | Runecloth Shoulders | 13867 | 14048x7 14227x2 8170x4 14341x1 | CC WHDB

## Notes shown with a step

- Imperial Plate Bracers comes from a quest at level 50 in Tanaris.
- The Enchant 2H Weapon - Lesser Intellect formula is sold by Kithas in Orgrimmar (https://www.wow-professions.com/forever/npc/kithas, https://wow.gg/professions/forever/enchanting). Shown to Horde characters only.
- Engineering at 55 was a one point seam between two shipped ranges: Handful of Copper Bolts now runs to 56.

## Gathering

Mining, Herbalism and Skinning bands live in `MehloSkills/GatherData.lua`. A gathering row fills only skill points no recipe step covers. It needs nothing, makes no item and never enters the buy, send or craft lists. Zones are the Horde's; an Alliance character is shown only the contested ones. The contested list follows the territory column of https://metabot.gg/en/wow-forever/leveling, which reads the game files; Icy Veins' Forever zone list agrees for Ashenvale, Stonetalon Mountains and Hillsbrad Foothills. A herb or ore is listed in a band by the skill it needs, not by a per zone source.

Skill needed. Ore (WP WF WG RB): Copper 1, Tin 65, Silver 75, Iron 125, Gold 155, Mithril 175, Truesilver 230, Thorium 245, Rich Thorium 275. Herbs (WG RB, WF and WP where stated): Peacebloom 1, Silverleaf 1, Earthroot 15, Mageroyal 50, Briarthorn 70, Stranglekelp 85, Bruiseweed 100, Wild Steelbloom 115, Kingsblood 125, Liferoot 150, Fadeleaf 160, Goldthorn 170, Khadgar's Whisker 185, Firebloom 205, Purple Lotus 210, Sungrass 230, Ghost Mushroom 245, Gromsblood 250, Golden Sansam 260, Dreamfoil 270, Mountain Silversage 280, Plaguebloom 285. Skinning (WP WG RB): creature level 1 to 10 needs 1; 11 to 20 needs (level - 10) x 10; above 20 needs level x 5.

- Mining 1-65: Durotar (WP WF WG)
- Mining 65-125: The Barrens, Ashenvale (WP WF; Barrens RB)
- Mining 125-175: Thousand Needles, Arathi Highlands, Desolace (WP WF; Arathi RB WG)
- Mining 175-245: The Hinterlands, Tanaris (WP WF RB)
- Mining 245-300: Un'Goro Crater, then Winterspring (WP WF)
- Herbalism 1-70: Durotar, Mulgore, Tirisfal Glades (WP WF WG)
- Herbalism 70-115: Silverpine Forest (WP WF)
- Herbalism 115-170: Stonetalon Mountains, Hillsbrad Foothills (WP WF WG RB)
- Herbalism 170-205: Stranglethorn Vale, Arathi Highlands (WP WF WG)
- Herbalism 205-230: Tanaris, Searing Gorge (WP WF WG)
- Herbalism 230-270: The Hinterlands (WP WF WG)
- Herbalism 270-300: Felwood (WP WF RB)
- Skinning 1-75: Durotar, Mulgore (WP WG RB)
- Skinning 75-150: The Barrens (WP WG RB)
- Skinning 150-225: Thousand Needles, Highperch wyverns 28-31 (WP RB)
- Skinning 225-250: Feralas (WP WG RB)
- Skinning 250-300: Un'Goro Crater (WP RB)

## Not shipped

- Replaced by the primary route: Heavy Mithril Gauntlet (7919), Dense Weightstone (12643), Heavy Armor Kit (4265), Black Mageweave Gloves (10003).
- Not confirmed by a second source: Thorium Grenade, Swarmtender's Gloves, Cord and Footpads, Mooncloth, Alchemy transmutes from 225 to 240, the First Aid potion step at 80-90.
- No stated item id (potions, several Leatherworking and Tailoring alternatives) or no stated skill range: left out.
- Tools (Arclight Spanner, Gyromatic Micro-Adjustor): crafted once and kept, left out.
