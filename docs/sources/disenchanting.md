# Disenchant results used by Mehlo Market

The table lives in `MehloMarket/Disenchant.lua`, keyed by item level. A row answers only when a second Forever source agrees with the primary guide. By owner ruling the primary guide is wow-professions.com, and each row needs one other independent Forever source. A Forever Mastery copy of the primary guide is not independent and does not count. A row without that second source stays in the code marked unconfirmed, and Market answers nothing for it.

## Sources

- WP: https://www.wow-professions.com/forever/disenchanting-guide , read 2026-12-19. One table for armor and weapons, keyed by the item's required level.
- TS: Timesaver's Forever page, read 2026-12-19 (its exact address was not recorded when read; record it at the next read). Gives disenchant results per item taken from Wowhead's Forever data.

Mapping: required level plus 5 gives the item level band used in the code. Required 1-10 is item level up to 15, required 11-15 is 16-20, and so on, up to required 56-60 as item level 61-65. A research pass read this from Forever Mastery; the existing code bands use the same steps.

## Rows

| item level | dust and count | essence and count | shard | status | sources |
| --- | --- | --- | --- | --- | --- |
| up to 15 | Strange Dust 1-2 | Lesser Magic Essence 1-2 | none | confirmed | WP, TS |
| 16-20 | Strange Dust 2-3 | Greater Magic Essence 1-2 | Small Glimmering Shard | confirmed | WP, TS |
| 21-25 | Strange Dust 4-6 | Lesser Astral Essence 1-2 | Small Glimmering Shard | unconfirmed | WP only |
| 26-30 | Soul Dust 1-2 | Greater Astral Essence 1-2 | Large Glimmering Shard | confirmed | WP, TS |
| 31-35 | Soul Dust 2-5 | Lesser Mystic Essence 1-2 | Small Glowing Shard | unconfirmed | WP only |
| 36-40 | Vision Dust 1-2 | Greater Mystic Essence 1-2 | Large Glowing Shard | unconfirmed | WP only |
| 41-45 | Vision Dust 2-5 | Lesser Nether Essence 1-2 | Small Radiant Shard | confirmed | WP, TS |
| 46-50 | Dream Dust 1-2 | Greater Nether Essence 1-2 | Large Radiant Shard | confirmed | WP, TS |
| 51-55 | Dream Dust 2-5 | Lesser Eternal Essence 1-2 | Small Brilliant Shard | unconfirmed | WP only |
| 56-60 | Illusion Dust 1-2 | Greater Eternal Essence 1-2 | Large Brilliant Shard | unconfirmed | WP only |
| 61-65 | Illusion Dust 2-5 | Greater Eternal Essence 1-3 | Large Brilliant Shard | unconfirmed | WP only |

The 56-60 and 61-65 rows can also drop a Nexus Crystal per WP, with no stated chance; the code leaves it out.

## Chances

Green armor: dust 75 percent, essence 20, shard 5. WP states the shard share as 3 to 5 percent; the code uses 5. Green weapons: dust 20, essence 75, shard 5. A row with no shard gives the 5 percent to dust on armor (80/20) and to essence on weapons (20/80). TS sample items agreed within a few points (for example a level 26-30 chest piece at 77 dust, 19 essence, 5 shard).

## Blue and epic items

No Forever source gives the counts. WP says a blue item always gives a shard of its own row (and a Nexus Crystal about half a percent of the time at the top rows), but a shard count of 1 is only a Classic fact. Market answers nothing for blue and epic items until a Forever source gives the counts.

## What is confirmed and what is open

- Confirmed by two sources: the materials and the shares of the five confirmed rows (the second source's sample items fit them).
- Open: counts per drop for every row come from WP alone (the second source's sample items show shares and materials, not counts); read the counts on the next pass of the second source.
- Open: the six unconfirmed rows; blue and epic items; item levels above 65.
- Open, one unverified addon: it says weapons of item level 21-30 give Greater Magic Essence, not Astral. One unverified source changes nothing; the table keeps the WP row.
- Searched and not available on 2026-12-19: the Wowhead Forever spell page for Disenchant refused the fetch (HTTP 403); no other public Forever page with a disenchant table was found.

## How the code uses it

Outcomes returns nothing for an unconfirmed row; Market then shows no disenchant line and no advice line for an item a character with Enchanting could disenchant (Mehlo Gear's grey "no clear answer" line still shows when Gear has no answer). To confirm a row, set `confirmed = true` on it in `MehloMarket/Disenchant.lua` after a second Forever source agrees, and update the Rows table here.
