# FFA Loot Wheel

A World of Warcraft: Forever addon for groups that loot with **Free For All**.
When an item drops, everyone sees the same wheel spin and stop on the winner, and the addon keeps track of who still has to hand what to whom.

On CurseForge it is published as **Free for all item rolls**.

## How it works

- The addon switches itself on when you are in a party or raid whose loot method is Free For All, and off again otherwise. A minimap button (or `/ffa off`) switches it off for you even in such a group.
- It reads the group roster, so every online member is on the wheel, including friends who do not have the addon.
- The **group leader's** addon learns about a drop (green or better) in two ways:
  - someone with the addon opens a corpse, and the items on it are reported before anyone takes them;
  - the game's own "X receives loot: [item]" line, so a drop is rolled even when the person who picked it up does not have the addon.
- The leader's addon owns the roll: it picks the winner and tells everyone exactly where the wheel stops. Every wheel lands on the same spot.
- The leader posts the winner in group chat, with where the item is: still on the corpse, already with the winner, or with someone else who should trade it over.
- **Hand-overs are tracked.** If you are holding an item someone else won, the addon remembers it. Open a trade with that player and the item is put into the trade window for you, with a small list beside the window showing what went in. `/ffa trade` shows everything you still hold for others and what others hold for you.
- **Who won what.** `/ffa history` opens a window with this run's loot per player.

Only the leader needs the addon for rolls to happen. Members without it see the winners in chat; members with it also see the wheel, the history and their hand-overs.

## Install

1. Copy the `FFALootWheel` folder into the `Interface\AddOns` folder of your **Forever** installation (not the Retail or Classic one).
2. Restart the game.
3. Everyone in the group should do the same.

With auto-loot on, whoever opens the corpse picks the item up before the wheel has stopped. The roll still happens, and the item is then tracked as something they hold for the winner.

## Commands

| Command | What it does |
| --- | --- |
| `/ffa on` / `off` / `toggle` | Switch the addon on or off for yourself (same as left-clicking the minimap button) |
| `/ffa status` | Is the wheel active, who leads, who is in the group |
| `/ffa who` | Which group members have the addon |
| `/ffa history` | Window: who won what this run. `/ffa history all` shows every recorded win |
| `/ffa history print [n]` | The last wins and a tally per player, as chat lines |
| `/ffa trade` | Window: items you hold for others, items others hold for you, and settled hand-overs |
| `/ffa trade auto on\|off` | Put owed items into a trade by itself (on by default) or wait for a click on Put in |
| `/ffa spin [item link]` | Leader: spin for an item by hand (chests, traded items, anything) |
| `/ffa quality 2-5` | Leader: lowest quality that is rolled (2 green, 3 blue, 4 epic, 5 legendary) |
| `/ffa materials on\|off` | Leader: roll crafting materials too (off by default) |
| `/ffa announce on\|off` | Leader: post winners in group chat |
| `/ffa minimap` | Hide or show the minimap button |
| `/ffa resetpos` | Put the windows back where they started (they remember where you drag them) |
| `/ffa clear` | Wipe the win history |
| `/ffa test` | Spin a demo wheel only you can see |
| `/ffa show` / `/ffa hide` | Open or close the wheel window |
| `/ffa debug [n]` | What the addon saw and decided, for when a drop did not roll |

The minimap button: left-click switches the addon on or off, right-click opens the history, shift-click opens the hand-overs, drag moves it.

## Notes

- From a loot window, only loot from dead creatures is rolled. Chests, lockboxes, herbs and ore are skipped; the leader can use `/ffa spin` for those.
- A pick-up by a member without the addon is rolled whatever it came from, because the chat line does not say. The leader's own pick-ups are only rolled from the loot window.
- Quest items, money and currencies are never rolled.
- Crafting materials (cloth, leather, ore, herbs, raw gems, enchanting and elemental materials) are not rolled unless the leader turns them on with `/ffa materials on`. Gear, recipes and cut gems still roll.
- The same corpse is only rolled once, however many people open it.
- The addon never accepts a trade for you. It only puts the owed item into the window; you still press Trade.
- A hand-over is ticked off when the trade completes with the item in it. Items given some other way can be marked Done by hand in `/ffa trade`.

## Development

- `lua tests/run.lua` runs the tests against a stand-in for the game (see the top of `tests/harness.lua`).
- `powershell -File tools\package.ps1` builds `dist\FFALootWheel-<version>.zip` for upload.
- The version is the `## Version:` line in `FFALootWheel/FFALootWheel.toc` and `ns.VERSION` in `Core.lua`; keep them the same. Changes are listed in `CHANGELOG.md`.

## Fonts

The windows use Marcellus, Marcellus SC and Barlow Semi Condensed, shipped unmodified in `FFALootWheel/Fonts` under the SIL Open Font License (the `OFL-*.txt` files beside them).
