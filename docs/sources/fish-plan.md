# Fishing and cooking plan data used by Mehlo Skills

Data lives in `MehloSkills/FishPlanData.lua`. A row ships when wow-professions plus one independent Forever source agree; weaker ones are named below. No guide wording is copied. Checked 2026-12-23 for WoW Forever.

## Source codes

- WP-FC: https://www.wow-professions.com/forever/fishing-and-cooking-leveling-guide
- WP-F: https://www.wow-professions.com/forever/fishing-leveling-guide
- WP-C: https://www.wow-professions.com/forever/cooking-leveling-guide
- FF: https://foreverfishing.co/fishing/ (fan site; uses older game data where nobody checked a spot, so its shares alone are weak)
- WF: https://wowforever.be/tradeskills/forever/
- WT-F: https://www.warcrafttavern.com/forever/guides/fishing-leveling/
- WT-C: https://www.warcrafttavern.com/forever/guides/cooking-leveling/
- WH-C: https://www.wowhead.com/forever/profession-leveling-guides/cooking
- WHDB: https://www.wowhead.com/forever/item=<id>
- GAME: read in the game client or the addon's saved records.

## Fishing

Skill to cast and skill where no fish get away:

- Durotar 1/25 (WF FF WT-F)
- Orgrimmar 1/75 (WF FF; WT-F says 25)
- The Barrens 1/75 (WF FF)
- Stonetalon and Ashenvale 55/150 (WF FF WT-F)
- Dustwallow and Thousand Needles 130/225 (WF FF WT-F)
- Feralas 205/300 (WF FF WT-F)

Map pins from FF only, except Sun Rock Retreat pond 45.5, 60.9, GAME (minimap, while catching there).

Bait sellers Kulwia and Shandrina: WP-FC, pins FF. Sheendra Tallgrass and 12 Bright Baubles: WP-FC.

## Shares

Numbers only for Orgrimmar (FF, WP-FC counts, player catches), Stonetalon and Mystral Lake (FF, WP-FC counts). Other stops name fish in order without numbers. Once a zone holds 30 logged catches the player's own shares replace them.

## Zone levels

FF. The game call C_Map.GetMapLevels returns 0, 0 for these zones in Forever (GAME), so it is not used.

## Ranks

Fishing: Journeyman skill 50 level 10; Expert skill 125 level 20, book from Old Man Heming, Booty Bay; Artisan skill 225 level 35, quest from Nat Pagle (WP-F WT-F FF).

Cooking: Journeyman skill 50; Expert Cookbook at 125 from Wulan in Shadowprey Village (WP-C WT-C WH-C); Artisan at 225 and level 35, Clamlette Surprise for Dirge Quikcleave (WP-C WT-C WH-C).

## Cooking

- Smallfish 1-50 and Longjaw 50-100 (WP-C); Longjaw and Catfish recipes from Naal Mistrunner (WP-FC WP-C).
- Catfish 100-175 (WP-FC WH-C).
- Mithril Head Trout 175-225, recipe from Shankys (WP-C WT-C FF).
- Redgill 225-300, recipe from Kelsey Yance (WT-C, WP-C as the alternative).
- Cooked ids: Slitherskin 787, Albacore 5095, Mithril Head Trout 8364, Redgill 13930 (WT-C WHDB); smallfish, longjaw and catfish from `MehloMarket/Paths.lua`.
- Raw Mithril Head Trout 8365 and Raw Redgill 13758: GAME (saved Cooking recipe reagents).

## Estimates

Catches per skill point come from guide catch counts: 1-75 0.96, 75-130 2.0, 130-205 3.2, 225-255 2.0 (about 60 trout), 255-300 3.33 (about 150 Redgill) (WP-FC; WF WT-F). 205-225 has no Forever count and none is shown. The cooking rate of 1.1 crafts per point is 55 raw fish per 50 points.

## Not in this file

Where to cook: any campfire you place (WP-C; the player knows Basic Campfire).

