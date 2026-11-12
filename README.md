# FFA Loot Wheel

A World of Warcraft: Forever addon for groups that loot with **Free For All**.
When an item drops, everyone sees the same wheel spin and stop on the winner.

## How it works

- The addon switches itself on when you are in a party or raid whose loot method is Free For All, and off again otherwise.
- It reads the group roster, so every online member is on the wheel, including friends who do not have the addon.
- When any member with the addon opens a corpse, the items on it (green or better) are reported to the **group leader**.
- The leader's addon owns the roll: it picks the winner and tells everyone exactly where the wheel stops. Every wheel lands on the same spot.
- The leader posts the winner in group chat, and every client keeps a history of who won what.
- The winner then loots the item from the corpse (Free For All lets anyone take it).

The leader must have the addon installed. Members without it still see winners in chat.

## Install

1. Copy the `FFALootWheel` folder into the `Interface\AddOns` folder of your **Forever** installation (not the Retail or Classic one).
2. Restart the game or type `/reload`.
3. Everyone in the group should do the same.

Turn **auto-loot off**, or the person who opens the corpse will pick the item up before the wheel has stopped (they can still trade it to the winner).

## Commands

| Command | What it does |
| --- | --- |
| `/ffa status` | Is the wheel active, who leads, who is in the group |
| `/ffa who` | Which group members have the addon |
| `/ffa spin [item link]` | Leader: spin for an item by hand (chests, traded items, anything) |
| `/ffa quality 2-5` | Leader: lowest quality that is rolled (2 green, 3 blue, 4 epic, 5 legendary) |
| `/ffa announce on\|off` | Leader: post winners in group chat |
| `/ffa history [n]` | Show the last wins and a tally per player |
| `/ffa clear` | Wipe the history |
| `/ffa test` | Spin a demo wheel only you can see |
| `/ffa show` / `/ffa hide` | Open or close the wheel window |

## Notes

- Only loot from dead creatures is rolled automatically. Chests, lockboxes, herbs and ore are skipped; the leader can use `/ffa spin` for those.
- Quest items, money and currencies are never rolled.
- The same corpse is only rolled once, however many people open it.
