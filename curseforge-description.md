# Free for all item rolls

**Free For All loot, without the arguing.** With Free For All, whoever clicks the corpse first gets the item. This addon turns every worthwhile drop into a quick, fair wheel spin that the whole group watches together, tells everyone who won, and then keeps track of who still has to hand the item over.

Made for **World of Warcraft: Forever** (interface 16001). In the game's addon list it appears as **FFA Loot Wheel**.

## What it does

- **Turns itself on and off.** The addon is active only while you are in a party or raid whose loot method is Free For All. Change the loot method or leave the group and it goes quiet. A chat line tells you each time.
- **Knows who is in the group.** Every online member is put on the wheel automatically, including friends who have not installed the addon. Names are shown in their class colours.
- **Spots drops for you.** A drop is picked up in two ways: when someone with the addon opens a corpse, and from the game's own "X receives loot: [item]" line. Nobody has to type a command or link the item.
- **Spins a wheel everyone sees.** The group leader's addon picks the winner at random and sends the result to the group. Every player with the addon sees the same wheel spin for about six seconds and stop on the same name.
- **Announces the winner.** The leader's addon posts the result in party or raid chat, so players without the addon are told too. The message also says where the item is: still on the corpse, already with the winner, or with someone else who should trade it over.
- **Tracks who owes what.** If you picked up an item that someone else won, the addon remembers that you are holding it for them. Nothing gets forgotten at the end of a long run.
- **Hands items over for you.** Open a trade with a player you are holding an item for, and the item is placed in the trade window automatically. A small list beside the trade window shows what was put in, anything that could not be (soulbound, no longer in your bags), and what that player is holding for you. You still press Trade yourself.
- **Shows the loot split of the run.** `/ffa history` opens a window with one block per player: how many items they won, their share as a bar, and the items themselves. Players who have won nothing yet are listed too, so you can see at a glance who is behind.
- **One click to switch it off.** A small wheel on the minimap shows whether the addon is rolling, waiting or switched off. Click it to switch the addon off for yourself, even in the middle of a Free For All run, and click again to bring it back.

## An example

Your party of five kills a Twilight Raider and Mel picks up a green cloak.

1. The wheel window opens for everyone who has the addon. It shows the item and the five party members, one slice each.
2. The wheel spins, slows down and stops with the pointer on Aurelia.
3. Party chat shows: *FFA Wheel: Aurelia Vaelmont wins [Ranger Cloak of the Eagle] - Mel Durian looted it, please trade it over.*
4. The window closes by itself two seconds later.
5. Mel sees: *You are holding [Ranger Cloak of the Eagle] for Aurelia Vaelmont. Open a trade with them and it is put in for you.*
6. At the next break Mel opens a trade with Aurelia. The cloak is already in the trade window, and a list beside it confirms it. Mel presses Trade, and the hand-over is ticked off for both of them.

If several items drop at once, the wheel spins for them one after another. At the end of the run, `/ffa history` shows that Aurelia won four items, Mel three, and Rhovan none yet.

## How it changes your game

- **No more racing for the corpse.** It does not matter who loots first, because the wheel decides who the item belongs to.
- **No more "/roll for the cloak".** Nobody has to stop, link the item, wait for five rolls and work out who was highest. The roll starts by itself and takes a few seconds.
- **One result for everyone.** The leader's client makes the roll and every wheel shows the same outcome, so there is nothing to dispute.
- **No more "who had my boots?"** Items you hold for others and items others hold for you are listed in `/ffa trade` until they have changed hands.
- **Less clicking through your bags.** The owed item is put into the trade for you, so you do not have to find it among forty slots.
- **It leaves the game's rules alone.** The addon never loots an item and never accepts a trade. It decides the winner, reminds you, and places the item in the trade window; pressing Trade stays with you.

## Who needs to install it

- **The group leader must have it.** The leader owns every roll. Without the addon on the leader, nothing is rolled, and members who do have it are warned in chat.
- **Everyone else is optional, but gets more with it.** A member without the addon is still on the wheel and still reads the winner in group chat. A member with the addon also sees the wheel, the loot split, and gets their hand-overs tracked and placed in trades.

`/ffa who` shows which group members have the addon.

## What gets rolled

- **Uncommon (green) items and better**, by default. The leader can raise the bar to rare, epic or legendary.
- **Not crafting materials.** Cloth, leather, ore, herbs, raw gems, enchanting and elemental materials are skipped, so a stack of cloth does not start a wheel. The leader can turn them back on.
- **Never quest items, money or currencies.**
- **Each drop once.** A corpse that several people open is rolled a single time.
- **Chests and lockboxes** are not rolled automatically from the loot window. The leader can spin for any item by hand with `/ffa spin [item link]`.

## The windows

- **The wheel.** The item with its quality colour, one slice per player in their class colour, and the winner's slice lit when it stops.
- **Loot this run** (`/ffa history`). The split per player for the party session in progress. A button switches to every win ever recorded. Hover an item for its tooltip.
- **Hand-overs** (`/ffa trade`). What you hold for others and whether it is still in your bags, what others hold for you, and the latest settled ones. A line can be marked Done or dropped by hand, for an item given some other way.
- **The trade helper.** Appears beside the game's trade window only when the two of you have something to settle.

Every window can be dragged anywhere and opens there from then on, so the wheel does not have to sit in the middle of your screen.

## The minimap button

- **Left-click** switches the addon on or off for you.
- **Right-click** opens the loot split.
- **Shift-click** opens the hand-overs.
- **Drag** moves it around the minimap. `/ffa minimap` hides it.

Gold and turning: rolling for this group. Dull gold and still: on, but the group is not on Free For All. Grey with a red stroke: switched off.

## Commands

| Command | What it does |
| --- | --- |
| `/ffa on` / `off` / `toggle` | Switch the addon on or off for yourself |
| `/ffa status` | Is the wheel active, who leads, who is in the group |
| `/ffa who` | Which group members have the addon |
| `/ffa history` | Window: who won what this run (`/ffa history all` for every recorded win) |
| `/ffa history print [n]` | The last wins and a tally per player, as chat lines |
| `/ffa trade` | Window: items you hold for others, and items others hold for you |
| `/ffa trade auto on` / `off` | Put owed items into a trade automatically (on by default), or wait for a click |
| `/ffa spin [item link]` | Leader: spin the wheel for any item by hand |
| `/ffa quality 2-5` | Leader: lowest quality that is rolled (2 green, 3 blue, 4 epic, 5 legendary) |
| `/ffa materials on` / `off` | Leader: roll crafting materials too (off by default) |
| `/ffa announce on` / `off` | Leader: post winners in group chat (on by default) |
| `/ffa minimap` | Hide or show the minimap button |
| `/ffa resetpos` | Put the windows back where they started |
| `/ffa clear` | Wipe the win history |
| `/ffa test` | Spin a demo wheel that only you can see |
| `/ffa show` / `/ffa hide` | Open or close the wheel window |
| `/ffa debug` | What the addon saw and decided, for when a drop did not roll |

`/ffawheel` works in place of `/ffa`.

## Good to know

- **Auto-loot.** With auto-loot on, the person who opens the corpse picks the item up before the wheel has stopped. The roll still happens, and the item is tracked as something they hold for the winner. For items that cannot be traded, turn auto-loot off so the item waits on the corpse for the winner.
- **Soulbound items** cannot be put into a trade. The trade helper says so, and the line can be dropped in `/ffa trade`.
- **Pick-ups by players without the addon** are rolled whatever they came from, because the game's chat line does not say whether it was a creature, a chest or a lockbox.
- **Update together.** Version 1.1 fixes a case where an item was rolled twice. The fix is complete once everyone in the group has updated.
- **Try it alone first.** `/ffa test` spins a demo wheel without a group, so you can see the window before your next run.
- **No setup and no other addons needed.** Settings, history and hand-overs are saved between sessions.
