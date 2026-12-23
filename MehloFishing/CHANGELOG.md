# Changelog

## 0.2.1

- The game no longer asks you to set an interact key because of this addon. The interact setting is now changed only while your bobber is out.
- Your sound and interact settings go back to what they were when you log out, exit or reload.
- The bar now shows when you log in, reload or pass a loading screen with your pole on. A bar you closed stays closed.
- A saved last name is no longer lost when the game does not send it. A renamed character does not keep the old last name.

## 0.2.0

- The bar shows the plan stop from Mehlo Skills when it is installed: the stop name, a line saying whether your own catches back it, and an Open plan button. With Mehlo Skills missing the rows stay empty.
- The window now shows a Pole row and a Lure row with item icons. The pole row shows the icon, name, the +N bonus (green only when above zero) and a note: Worn, or In your bags with an Equip button when a weapon is worn instead.
- The lure row shows the lure on the pole with its icon, name, +N and about how many minutes are left. The minutes refresh every 15 seconds, only while the window is open and a lure is on.
- With no lure on and lures in your bags, a picker button shows the lure Apply will use (the strongest by default, moving to the next kind when a stack runs out). When you carry two or more kinds, click it to open a list under the row and choose another. The list does not filter by Fishing skill, because the game gives no requirement to filter on.
- Apply is greyed with "Equip the pole first." while the pole is only in your bags. In a fight Equip, Apply and the picker are greyed and return after it.
- The window can now be opened, closed, moved and resized during a fight, and Escape closes it.
- Fixed: the fish key could keep its loot binding when a fight started.
- Fixed: errors from hidden names and other units during a fight.
- Equip and Apply use the same button style as Open plan.
- The character name, Effective and breakdown lines now sit together on the dark panel.
- Double right-click now casts with "One key" turned off.
- The breakdown line no longer names the lure: "Skill 135, pole +0, lure +75".
- The window is taller to fit the new rows.
- The window now retries opening itself after a reload when the first attempt did not take.
- Replaces the old "Use lure" button with Apply.
- The plan stop sits under the Pole and Lure rows: a "Plan stop" label, the stop name, an Open plan button and a detail line. The tabs move down to make room while it shows.
- Fixed: a fish could stay listed as "item 6289" instead of its name. The open window now redraws when the game delivers the name. This was also in 0.1.0.

## 0.1.0

- First release. One key, set in Key Bindings under "Mehlo Fishing", puts the best fishing pole you carry on, casts, and loots the bobber, with no mouse aiming. Each press does the next thing.
- Double right-click on open ground casts Fishing, while the pole is on. A single right-click is never touched, a right-click on the bobber stays the game's own, and it never puts the pole on. Loot with the fish key or by right-clicking the bobber yourself.
- There is no automatic recast. The game needs a key press or click for every cast, so after you loot, the next fish key press or double right-click casts.
- A Use lure button on the bar applies a lure you already carry to the pole.
- One window shows your Fishing skill with the pole and lure bonus, and two tabs: This session (fish since the pole went on, ending on a zone change or 30 minutes without a catch) and Lifetime (saved catches by zone). Fish are valued at the lowest buyout from the last Market scan when Mehlo Market is installed; a fish with no price shows "?". Open it with `/mehlofishing`, or on the Lifetime tab with `/mehlofishing catches`.
- A louder splash setting turns the effects up and the music and ambience down while the pole is on.
- The fish key and the Use lure button accept both key down and key up clicks, so they work when the game's "cast on key down" setting is on.
- While the pole is on, the addon turns on the game's soft target interact setting for the bobber. Every setting it changes is saved first and put back when the pole comes off, and again at your next login if the game ended before that. Your own key bindings are never changed.
- Nothing casts or loots without a key press from you, and nothing happens in combat.
- A small read-only function, MehloFishing_GetCatches(guid), lets other addons read the saved catches of a character.