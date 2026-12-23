# Changelog

## 0.8.0

- More leveling steps: Enchanting enchants, Blacksmithing 255 to 270, Leatherworking 265 to 300 and Engineering at 55. Reagents for the new steps count as wanted, so the tooltip can say who needs them.

## 0.7.0

- Mehlo Market has its own small window. Open it from the addon list by the minimap or with `/mehlomarket`. It shows how old your prices are, the tooltip checkboxes and how many characters have known professions.
- Escape or the X closes it and you are back in the game, with no Game Menu. You can drag it, and it remembers its place. It also opens during a fight.
- The settings under Options, AddOns, Mehlo Market are still there and change the same things.

## 0.6.1

- A stopped or partial scan no longer replaces a recent lower price with a higher one.
- Listings that arrive late in a scan are now read.
- Enchanting is found when your first profession slot is empty.
- The Scan prices button stays greyed out while the cooldown runs.
- Cloaks now get disenchant advice.

## 0.6.0

- Hover a fish and Mehlo Market now says what it cooks into and what your bagged fish are worth to your Cooking. It shows each saved character with Cooking, how many Cooking points the fish in your bags give (an estimate), and what you caught with Mehlo Fishing. A fish with no recipe row shows only the price and your catches. Any line whose data is missing is left out.

## 0.5.1

- The dust, essence and shard an item can give when you disenchant it were wrong for Forever. Mehlo Market now follows published Forever guides. Where no second source confirms a range, Mehlo Market gives no disenchant value and no advice: no "Disenchant" line, and no "sell to vendor", "auction it" or "disenchant it" line, for that item on a character that could disenchant it. Blue and purple items are in that group for now. The price lines still show.

## 0.5.0

- On gear that Mehlo Gear has no clear answer for, Mehlo Market no longer says "sell to vendor", "auction it" or "disenchant it". It shows a grey line, "Mehlo: no clear answer, compare before you sell", and the price lines stay. Grey junk items keep their advice. Bags, quivers, shirts, tabards, relics and profession tools keep today's behavior, and so does everything when Mehlo Gear is not installed, is turned off for its tooltip line, or is an older version.
- Mehlo Market can now tell Mehlo Skills three things: the leveling steps for a profession, what an item costs to buy, and what it sells for after the auction house cut. Each answer appears only when the price is recent. The next Mehlo Skills release shows them.

## 0.4.2

- Mehlo Market no longer shows a disenchant estimate or says "disenchant it" for items made by Enchanting, such as the Magic Wands. The game refuses to disenchant them, so the advice now falls back to selling or auctioning.

- Mehlo Market advice now counts the auction house cut. A buyout is compared with the vendor and disenchant values after the 5 percent the auction house keeps, so a wand that lists for 2s 3c no longer says "auction it" when the vendor pays 2s. The price lines still show the raw auction price.

- Mehlo Market no longer says "disenchant it" for the Lesser Mystic Wand and the Greater Mystic Wand, which Enchanting makes.

- Mehlo Market advice now takes the disenchant value after the same 5 percent auction house cut, because the materials only turn into gold when you sell them at the auction house. The price lines still show the raw prices. Deposits and the larger cut at neutral auction houses are not counted.

## 0.4.1

- When you look at another character's items in Mehlo Bags, the advice is now for that character, so it no longer says to send an item to the character already holding it.
- The advice for an item its holder can use now says "use it" instead of "keep it".

## 0.4.0

- Mehlo Market no longer scans the auction house by itself. Click Scan prices on the auction house to update prices; a bar shows the progress and Cancel stops it, keeping the prices already read.
- The Scan prices button sits beside the auction house tabs, with the status and a slim progress bar next to it and a close button to cancel. The button dims while a scan runs, and the bar sweeps while waiting for the price list.
- A cancelled scan still waits out the 15 minutes the game allows between scans.

## 0.3.0

- On gear that Mehlo Gear calls an upgrade (for you, or for another of your characters when the item is unbound Bind on Equip), the sell or auction line is dropped so the tooltip does not contradict itself. Nothing changes when Mehlo Gear is not loaded or says nothing.

- A recipe one of your characters has the profession for and has not learned now reads "Mehlo: keep it to learn at <Profession> <skill>" (or "send it to <character> to learn at ..." for an unbound recipe and another of your characters), instead of "auction it". It needs Mehlo Skills, stays quiet when its data is missing, and obeys the keep and advice settings.

## 0.2.0

- The advice line now says "Mehlo: send it to <character> to make <item>" (or "keep it to make <item>" on the character that can use it) for profession reagents one of your characters needs, instead of "sell to vendor" or "auction it".
- It reads what Mehlo Skills recorded (recipes, reagents, skill) and what Mehlo Bags counts, never writes to them, and stays quiet where data is missing.
- When a character might need an item but its profession window has not been opened yet, the vendor and auction advice is replaced by a grey hint to open it.
- A new setting turns this off.
- The settings and the compartment tooltip say when Mehlo Skills is needed and when the leveling data is for another game build.
- `/mehlomarket paths` checks the leveling data's item ids.

## 0.1.0

First release.

- Hovering an item shows its vendor and auction prices: lowest buyout, market value and stack totals, with line settings.
- With an enchanter around, shows the expected disenchant value and which option to pick: sell, disenchant or auction.
- Never advises auctioning a soulbound item, and shows when prices are still loading.
- Reads in plain words and shows its state in the addon compartment.
- Read-only: it never buys, bids, posts or cancels.
