# Fishing and cooking plan data used by Mehlo Skills

The data lives in `MehloSkills/FishPlanData.lua`. Each stop, rank and recipe is a fact recorded by item id or zone name; no guide wording is copied. Checked for the WoW Forever client.

## Source codes

- WP-FC: https://www.wow-professions.com/forever/fishing-and-cooking-leveling-guide
- WP-F: https://www.wow-professions.com/forever/fishing-leveling-guide
- WP-C: https://www.wow-professions.com/forever/cooking-leveling-guide
- WH-C: https://www.wowhead.com/classic/item=<id> (Classic era, not Forever)

## What each block uses

STOPS zone and skill ranges: WP-FC and WP-F. Zone level ranges and fish shares: WH-C item pages for ids 6361, 6303, 6289, 6291, 6308; these are Classic community numbers, zone wide, and Forever may differ, so the plan tags them "Classic ref". The Barrens band is a candidate only: only the Classic share supports it. Fishing ranks (Journeyman needs Fishing 50 and level 10; Expert needs level 20 and Fishing 125; Artisan needs level 35 and Fishing 225 plus a quest): WP-F. Cooking bands (smallfish or slitherskin 1 to 50, longjaw 50 to 100, catfish 100 to 150), Journeyman Cooking needs Cooking 50 and skill stops at 75 without it: WP-C. Recipe sellers: WP-FC and WP-C. Cooked item ids for smallfish, longjaw and catfish: `MehloMarket/Paths.lua` (see docs/sources/professions.md).

Nightcrawlers at Sun Rock Retreat: WP-FC says to buy 7 from Kulwia, that 2 are needed until Fishing 150, and to keep the other 5 for later. The plan line says the same three things.

## Estimates

Catches per skill point are worked out from the guide's catch counts per band (about 70 to 75 fish for Fishing 1 to 75, about 110 for 75 to 130, about 240 for 130 to 205); the guide does not state a per point number. The cooking rate of 1.1 crafts per point comes from the guide's 55 raw fish per 50 points. Both are shown as estimates.

## Unknown

Shown as unknown in the plan: the Forever minimum Fishing skill for each zone; where Raw Rainbow Fin Albacore is caught in Forever; the standing spot beyond the guide's wording; where to cook; the Dustwallow level range; the cooked Slitherskin Mackerel price (no source confirms its id); catches per point at Fishing 205 and above; the Artisan Cooking rank.

## Not in this file

Prices and bag counts are not data of this file: they come from Mehlo Market and Mehlo Bags at run time.