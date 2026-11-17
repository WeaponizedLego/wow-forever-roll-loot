# Changelog

## 1.1.1

### New
- **Clear out old hand-overs.** Every line in the list beside the trade window has a Drop button, for items you will not hand over after all. `/ffa trade` has **Clear all**, which drops every open hand-over at once. Click it twice: the first click only asks.
- Hand-overs still open a day after the roll are cleared at your next login. They stay in the Settled list, marked as expired.

### Changed
- The list beside the trade window is a little wider, to make room for the new button.

## 1.1.0

### New
- **Hand-overs are tracked.** When you are holding an item that someone else won, the addon remembers it and tells you in chat.
- **Trading does the work for you.** Open a trade with a player you hold an item for and it is put into the trade window, with a small list beside the window showing what went in, what could not (soulbound, not in your bags, no free slot) and what that player holds for you. You still press Trade yourself.
- **`/ffa trade`** opens a window with everything you hold for others, what others hold for you, and the latest settled hand-overs. Each open line can be marked Done or dropped by hand.
- **`/ffa history` is now a window** showing who won what this run: one block per player with their share, a bar and their items. Group members who have won nothing are listed too. `/ffa history all` shows every recorded win. The old chat lines are at `/ffa history print`.
- **Minimap button.** A small wheel on the minimap shows whether the addon is rolling, waiting or switched off. Left-click switches it on or off, even inside a Free For All group. Right-click opens the history, shift-click the hand-overs, drag moves it. `/ffa minimap` hides it.
- **`/ffa on`, `/ffa off`, `/ffa toggle`** switch the addon on or off for yourself.
- **Windows remember where you put them.** Drag the wheel, the history, the hand-overs or the trade helper anywhere, and they open there from then on, also after a reload. `/ffa resetpos` puts them back.
- **New look** for the wheel window: class-coloured slices, the item's quality on its icon, the winner's slice lit, and the same style for every window.

### Changed
- The wheel window closes two seconds after the winner is shown.
- A win now records who picked the item up and which party session it belongs to.

### Fixed
- **Items rolled twice.** When two players with the addon opened the same corpse, the item could be rolled a second time. Everyone in the group should update for this fix to hold in every case.
- An error when leaving a group while the addon was active.

## 1.0.0

- First release: a synced wheel for Free For All loot, owned by the group leader, with winners announced in group chat.
- Drops are spotted from loot windows and from the game's "receives loot" lines, so only the leader needs the addon.
- Crafting materials, quest items, money and currencies are not rolled.
