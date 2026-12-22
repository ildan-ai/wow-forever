# Changelog

## 0.2.0

- The bar shows the plan stop from Mehlo Skills when it is installed: the stop name, a line saying whether your own catches back it, and an Open plan button. With Mehlo Skills missing the rows stay empty.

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