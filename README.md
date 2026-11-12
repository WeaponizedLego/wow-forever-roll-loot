# FFA Loot Wheel

A World of Warcraft: Forever addon for groups that loot with **Free For All**.
When an item drops, everyone sees the same wheel spin and stop on the winner.

## How it works

- The addon switches itself on when you are in a party or raid whose loot method is Free For All, and off again otherwise.
- It reads the group roster, so every online member is on the wheel, including friends who do not have the addon.
- The **group leader's** addon learns about a drop (green or better) in two ways:
  - someone with the addon opens a corpse, and the items on it are reported before anyone takes them;
  - the game's own "X receives loot: [item]" line, so a drop is rolled even when the person who picked it up does not have the addon.
- The leader's addon owns the roll: it picks the winner and tells everyone exactly where the wheel stops. Every wheel lands on the same spot.
- The leader posts the winner in group chat, with where the item is: still on the corpse, already with the winner, or with someone else who should trade it over. Every client keeps a history of who won what.

Only the leader needs the addon for rolls to happen. Members without it see the winners in chat; members with it also see the wheel.

## Install

1. Copy the `FFALootWheel` folder into the `Interface\AddOns` folder of your **Forever** installation (not the Retail or Classic one).
2. Restart the game or type `/reload`.
3. Everyone in the group should do the same.

With auto-loot on, whoever opens the corpse picks the item up before the wheel has stopped. The roll still happens, and the announcement asks them to trade it to the winner.

## Commands

| Command | What it does |
| --- | --- |
| `/ffa status` | Is the wheel active, who leads, who is in the group |
| `/ffa who` | Which group members have the addon |
| `/ffa spin [item link]` | Leader: spin for an item by hand (chests, traded items, anything) |
| `/ffa quality 2-5` | Leader: lowest quality that is rolled (2 green, 3 blue, 4 epic, 5 legendary) |
| `/ffa materials on\|off` | Leader: roll crafting materials too (off by default) |
| `/ffa announce on\|off` | Leader: post winners in group chat |
| `/ffa history [n]` | Show the last wins and a tally per player |
| `/ffa clear` | Wipe the history |
| `/ffa test` | Spin a demo wheel only you can see |
| `/ffa show` / `/ffa hide` | Open or close the wheel window |
| `/ffa debug [n]` | What the addon saw and decided, for when a drop did not roll |

## Notes

- From a loot window, only loot from dead creatures is rolled. Chests, lockboxes, herbs and ore are skipped; the leader can use `/ffa spin` for those.
- A pick-up by a member without the addon is rolled whatever it came from, because the chat line does not say. The leader's own pick-ups are only rolled from the loot window.
- Quest items, money and currencies are never rolled.
- Crafting materials (cloth, leather, ore, herbs, raw gems, enchanting and elemental materials) are not rolled unless the leader turns them on with `/ffa materials on`. Gear, recipes and cut gems still roll.
- The same corpse is only rolled once, however many people open it.
