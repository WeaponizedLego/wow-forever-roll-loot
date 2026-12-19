-- Hand-overs: the ledger of who holds what for whom, putting owed items into a trade,
-- telling a completed trade from a cancelled one, and the /ffa trade window.
-- Party: Glen (leader, addon), Bob (addon), Ann (no addon).
local H = dofile("tests/harness.lua")

-- Bags, the cursor and a trade window. One bag of 12 slots: client.bags[slot] =
-- { link, count, locked, bound }. client.trade is the open trade: .partner, .mine and
-- .theirs (slot -> { link, count }), and .seen, which is what the game reports of .mine:
-- an item dropped on a trade slot shows up there a moment later, as in the real game.
-- client.scripted = false makes the game ignore a drop that does not come from a click
-- (the test's press() stands for the click).
H.extend(function(client, env)
    client.bags, client.pickups, client.scripted, client.clicking = {}, 0, true, false
    local function lift(bag, slot, n)
        client.pickups = client.pickups + 1
        local item = bag == 0 and client.bags[slot]
        if client.cursor or not item or item.locked then return end
        item.locked = true
        client.cursor = { item = item, count = n or item.count or 1 }
    end
    env.C_Container = {
        GetContainerNumSlots = function(bag) return bag == 0 and 12 or 0 end,
        GetContainerItemInfo = function(bag, slot)
            local item = bag == 0 and client.bags[slot]
            if not item then return nil end
            return { hyperlink = item.link, stackCount = item.count or 1, isLocked = item.locked or false, isBound = item.bound or false }
        end,
        PickupContainerItem = function(bag, slot) lift(bag, slot) end,
        SplitContainerItem = function(bag, slot, n) lift(bag, slot, n) end,
        UseContainerItem = function() error("UseContainerItem is not for addons") end,
    }
    env.GetCursorInfo = function()
        if client.cursor then return "item", 0, client.cursor.item.link end
    end
    env.ClearCursor = function()
        if client.cursor then client.cursor.item.locked = false end
        client.cursor = nil
    end
    env.ClickTradeButton = function(i)
        local t, held = client.trade, client.cursor
        if not t or not held or t.mine[i] then return end
        if not client.scripted and not client.clicking then return end
        t.mine[i] = { link = held.item.link, count = held.count, item = held.item }
        client.cursor = nil
        env.C_Timer.After(0.2, function()
            if client.trade ~= t then return end
            t.seen[i] = t.mine[i]
            client.fire("TRADE_PLAYER_ITEM_CHANGED", i)
        end)
    end
    local function slotOf(side, i)
        local s = client.trade and client.trade[side][i]
        if s then return s.link, s.count or 1 end
    end
    env.GetTradePlayerItemLink = function(i) return (slotOf("seen", i)) end
    env.GetTradeTargetItemLink = function(i) return (slotOf("theirs", i)) end
    env.GetTradePlayerItemInfo = function(i)
        local link, count = slotOf("seen", i)
        if link then return "item", 1, count end
    end
    env.GetTradeTargetItemInfo = function(i)
        local link, count = slotOf("theirs", i)
        if link then return "item", 1, count end
    end
    env.TradeFrame = H.newWidget(client, "Frame", "TradeFrame")
    env.ERR_TRADE_COMPLETE, env.ERR_TRADE_CANCELLED = "Trade complete.", "Trade cancelled."
    local unitName = env.UnitName
    env.UnitName = function(unit)
        if unit ~= "NPC" then return unitName(unit) end
        local partner = client.trade and client.trade.partner
        return partner, partner and H.SURNAMES[partner]
    end
end)

-- The same item is written differently by each player: 1485 is the leader's link (the
-- one a roll announces), 1487 the one in my own bags, 1489 the trade partner's.
local function item(id, name)
    return { key = id .. ":" .. name, roll = H.link(id, name, 2, 1485), mine = H.link(id, name, 2, 1487), theirs = H.link(id, name, 2, 1489) }
end
local BOOTS, SPHERE, STAVE = item(9289, "Field Plate Boots of Defense"), item(9290, "Aurora Sphere"), item(9291, "Mistscape Stave")
local RING, CLOAK, HELM = item(9292, "Band of Vigor"), item(9293, "Ranger Cloak"), item(9294, "Glyphed Helm")
local BELT, ELIXIR, GLOVES, TUNIC = item(9295, "Glyphed Belt"), item(9296, "Elixir of Giants"), item(9297, "Aurora Gloves"), item(9298, "Raincaller Tunic")
local JUNK = item(1, "Cracked Bowl")
local FULL = { Glen = "Glen-Stone", Bob = "Bob-Reed", Ann = "Ann-Vale" }

local function ledger(client) return client.env.FFALootWheelDB.trades end
local function entry(client, roll)
    for _, e in ipairs(ledger(client)) do
        if e.roll == roll then return e end
    end
end
-- A finished roll, as Roll.lua tells the other parts.
local function win(client, winner, holder, it, id)
    local record = { t = math.floor(H.now()), winner = FULL[winner], link = it.roll, holder = FULL[holder], id = id, session = 1 }
    client.ns.Fire("WIN", record, {})
    return record
end

local function open(client, partner, mine)
    client.trade = { partner = partner, mine = mine or {}, seen = {}, theirs = {} }
    for i, s in pairs(client.trade.mine) do client.trade.seen[i] = s end
    client.fire("TRADE_SHOW")
end
local function offer(client, slot, it) -- the partner puts something in
    client.trade.theirs[slot] = { link = it.theirs, count = 1 }
    client.fire("TRADE_TARGET_ITEM_CHANGED", slot)
end
-- The trade ends. `completed`: the items change hands. `silent`: the game says nothing.
local function finish(client, completed, silent)
    local t = client.trade
    for _, s in pairs(t.mine) do
        if s.item then
            s.item.locked = false
            if completed then
                s.item.count = (s.item.count or 1) - s.count
                for slot, held in pairs(client.bags) do
                    if held == s.item and held.count < 1 then client.bags[slot] = nil end
                end
            end
        end
    end
    if completed then
        for _, s in pairs(t.theirs) do
            for slot = 12, 1, -1 do
                if not client.bags[slot] then
                    client.bags[slot] = { link = s.link, count = 1 }
                    break
                end
            end
        end
    end
    client.trade = nil
    client.fire("TRADE_CLOSED"); client.fire("TRADE_CLOSED")
    if not silent then client.fire("UI_INFO_MESSAGE", 3, completed and "Trade complete." or "Trade cancelled.") end
    client.fire("BAG_UPDATE_DELAYED")
end
local function traded(client) -- how many trade slots of mine are filled
    local n = 0
    for _ in pairs(client.trade.mine) do n = n + 1 end
    return n
end

-- What a window shows. A widget counts only while it and everything it sits in is shown.
local function shown(w)
    while w do
        if rawget(w, "shown") == false then return false end
        w = rawget(w, "parent")
    end
    return true
end
local function popup(client) return client.env.FFALootWheelTradePopup end
local function ledgerWindow(client) return client.env.FFALootWheelTradeFrame end
local function up(w) return w ~= nil and w:IsShown() end
local function row(client, w, it)
    for _, f in ipairs(client.frames) do
        if rawget(f, "parent") == w and rawget(f, "title") and shown(f) and f.title.text:find(it.key:match(":(.+)$"), 1, true) then return f end
    end
end
local function sub(client, w, it)
    local r = row(client, w, it)
    return r and r.sub.text or "(no row)"
end
local function button(r, label)
    for _, b in ipairs(r and r.buttons or {}) do
        if b.shown and b.label.text == label then return b end
    end
end
local function press(client, r, label)
    local b = assert(button(r, label), "no " .. label .. " button")
    client.clicking = true
    b.scripts.OnClick(b)
    client.clicking = false
end
-- Does a heading or note of the window match? (Texts made on the window itself.)
local function says(client, w, pattern)
    for _, c in ipairs(w.children) do
        local text = rawget(c, "text")
        if c.shown and type(text) == "string" and text:find(pattern) then return true end
    end
    return false
end

local glen, bob = H.newClient("Glen"), H.newClient("Bob")
H.login()

H.section("1. the ledger: what I hold for others and what others hold for me")
H.check(type(ledger(glen)) == "table" and #ledger(glen) == 0, "starts empty")
win(glen, "Ann", "Glen", BOOTS, "r1")
local e = entry(glen, "r1")
H.check(#ledger(glen) == 1 and e and e.kind == "give" and e.who == "Ann-Vale" and e.key == BOOTS.key and e.link == BOOTS.roll
    and type(e.t) == "number" and e.done == nil, "I looted what Ann won: one open hand-over, to give")
H.check(H.has(glen.out, "You are holding .*Field Plate Boots of Defense.* for .*Ann Vale.*Open a trade with them and it is put in for you"),
    "and a chat line says so")
local lines = #glen.out
win(glen, "Glen", "Bob", SPHERE, "r2")
e = entry(glen, "r2")
H.check(e and e.kind == "get" and e.who == "Bob-Reed" and #glen.out == lines, "Bob looted what I won: one to get, no chat line of ours")
win(glen, "Glen", "Glen", JUNK, "r90"); win(glen, "Ann", "Bob", JUNK, "r91"); win(glen, "Bob", "Bob", JUNK, "r92")
H.check(#ledger(glen) == 2, "my own win in my own bags, and other people's business, are not hand-overs")
local onCorpse = win(glen, "Ann", nil, STAVE, "r3")
H.check(#ledger(glen) == 2, "an item still on the corpse is nobody's to hand over yet")
onCorpse.holder = "Glen-Stone"
glen.ns.Fire("HOLDER", onCorpse); glen.ns.Fire("HOLDER", onCorpse)
e = entry(glen, "r3")
H.check(#ledger(glen) == 3 and e and e.kind == "give" and e.who == "Ann-Vale", "picked up by me later: now I owe it, once")
H.check(H.has(glen.out, "You are holding .*Mistscape Stave"), "with its chat line")
glen.slash("off")
win(glen, "Ann", "Glen", JUNK, "r93")
H.check(#ledger(glen) == 3, "switched off: nothing is recorded")
glen.slash("on"); H.pump(1)
win(glen, "Ann", "Glen", RING, "r4"); win(glen, "Glen", "Ann", CLOAK, "r5")
H.check(#glen.ns.Trade.Pending("give") == 3 and #glen.ns.Trade.Pending("get") == 2 and #glen.ns.Trade.Pending("give", "Bob-Reed") == 0,
    "three to give (all to Ann), two to get")

H.section("2. a trade opens with a player I hold items for")
glen.bags = { { link = BOOTS.mine }, { link = JUNK.mine }, { link = RING.mine, bound = true } }
open(glen, "Ann")
H.check(traded(glen) == 1 and glen.trade.mine[1].link == BOOTS.mine and glen.cursor == nil, "the owed item is put into the first trade slot, nothing left on the cursor")
H.check(up(popup(glen)) and popup(glen).point[2] == glen.env.TradeFrame, "the list is shown beside the game's trade window")
H.check(says(glen, popup(glen), "You hold for Ann Vale"), "headed with whose items they are")
H.check(sub(glen, popup(glen), BOOTS):find("Being put in"), "the game has not shown the item yet: " .. sub(glen, popup(glen), BOOTS))
H.pump(0.5)
H.check(sub(glen, popup(glen), BOOTS):find("In the trade") and not button(row(glen, popup(glen), BOOTS), "Put in"), "then it is in the trade, with no button")
H.check(sub(glen, popup(glen), STAVE):find("Not in your bags") and not button(row(glen, popup(glen), STAVE), "Put in"), "an item that is gone from my bags is said to be")
H.check(sub(glen, popup(glen), RING):find("Soulbound") and glen.bags[3].locked ~= true, "a soulbound one is left alone and said to be")
H.check(says(glen, popup(glen), "Ann Vale holds for you") and sub(glen, popup(glen), CLOAK):find("Not in the trade yet"), "what Ann owes me is listed as a reminder")
H.check(row(glen, popup(glen), SPHERE) == nil, "what Bob owes me is not part of a trade with Ann")
offer(glen, 1, CLOAK)
H.check(sub(glen, popup(glen), CLOAK):find("In the trade"), "and ticked when she puts it in")

H.section("3. the trade completes: the hand-overs in it are done")
glen.fire("TRADE_ACCEPT_UPDATE", 0, 1); glen.fire("TRADE_ACCEPT_UPDATE", 1, 1)
H.check(entry(glen, "r1").done == nil, "accepting alone settles nothing")
finish(glen, true)
H.check(entry(glen, "r1").done == "trade" and type(entry(glen, "r1").doneAt) == "number", "given: done by trade")
H.check(entry(glen, "r5").done == "trade", "received: done by trade")
H.check(entry(glen, "r3").done == nil and entry(glen, "r4").done == nil and entry(glen, "r2").done == nil, "what was not in the trade stays open")
H.check(H.has(glen.out, "Handed .*Field Plate Boots.* to .*Ann Vale") and H.has(glen.out, "Received .*Ranger Cloak.* from .*Ann Vale"), "both said in chat")
H.check(not up(popup(glen)), "the list closes with the trade")

H.section("4. a trade that is cancelled, and one the game says nothing about")
glen.bags[4] = { link = STAVE.mine }
open(glen, "Ann"); H.pump(0.5)
H.check(glen.trade.mine[1] and glen.trade.mine[1].link == STAVE.mine and sub(glen, popup(glen), STAVE):find("In the trade"), "the staff is in my bags now and goes in")
glen.fire("TRADE_ACCEPT_UPDATE", 1, 0)
finish(glen, false)
H.pump(3)
H.check(entry(glen, "r3").done == nil and glen.bags[4] and not glen.bags[4].locked, "cancelled after I accepted: still owed, still in my bags")
open(glen, "Ann"); H.pump(0.5)
finish(glen, false); H.pump(3)
H.check(entry(glen, "r3").done == nil, "closed without anyone accepting: still owed")
open(glen, "Ann"); H.pump(0.5)
glen.fire("TRADE_ACCEPT_UPDATE", 1, 0)
finish(glen, true, true)
H.check(entry(glen, "r3").done == nil, "completed without the game's message: not settled on the spot")
H.pump(2.5)
H.check(entry(glen, "r3").done == "trade" and H.has(glen.out, "Handed .*Mistscape Stave"), "but the bags show it left: done")

H.section("5. the game ignores an item moved without a click: the button does it")
bob.scripted = false
win(bob, "Ann", "Bob", HELM, "r20")
bob.bags = { { link = HELM.mine } }
open(bob, "Ann")
H.check(bob.pickups == 1 and traded(bob) == 0 and bob.cursor == nil and not bob.bags[1].locked, "tried, refused, and the item is back in its slot, not on the cursor")
H.pump(2)
local r = row(bob, popup(bob), HELM)
H.check(up(popup(bob)) and r and r.sub.text:find("Did not go in by itself") and button(r, "Put in") ~= nil, "the list offers a Put in button: " .. sub(bob, popup(bob), HELM))
press(bob, r, "Put in")
H.check(traded(bob) == 1 and bob.trade.mine[1].link == HELM.mine and bob.cursor == nil, "a click on it puts the item in")
H.pump(0.5)
H.check(sub(bob, popup(bob), HELM):find("In the trade") and not button(row(bob, popup(bob), HELM), "Put in"), "and the button goes away")
finish(bob, false); H.pump(3)
open(bob, "Ann")
bob.fire("ADDON_ACTION_FORBIDDEN", "SomeOtherAddon", "ClickTradeButton()")
H.check(bob.env.FFALootWheelDB.tradeAuto == nil, "another addon being blocked is none of our business")
bob.fire("ADDON_ACTION_FORBIDDEN", "FFALootWheel", "ClickTradeButton()")
H.check(bob.env.FFALootWheelDB.tradeAuto == false and H.has(bob.out, "does not let an addon put items into a trade by itself"), "the game blocking our move switches the automatic move off, and says so")
finish(bob, false); H.pump(3)
local pickups = bob.pickups
open(bob, "Ann"); H.pump(2)
r = row(bob, popup(bob), HELM)
H.check(bob.pickups == pickups and r and r.sub.text:find("In your bags") and button(r, "Put in") ~= nil, "from then on nothing is moved until the button is clicked")
press(bob, r, "Put in"); H.pump(0.5)
bob.fire("TRADE_ACCEPT_UPDATE", 1, 0)
finish(bob, true)
H.check(entry(bob, "r20").done == "trade" and bob.bags[1] == nil, "and the hand-over completes as usual")
win(bob, "Ann", "Bob", JUNK, "r21")
H.check(H.has(bob.out, "You are holding .*Cracked Bowl.*click Put in"), "the chat line no longer promises it goes in by itself")
bob.slash("trade auto on")
H.check(bob.env.FFALootWheelDB.tradeAuto == true and H.has(bob.out, "by themselves"), "/ffa trade auto on switches it back")
H.check(not up(ledgerWindow(bob)), "and does not open the window")
open(bob, "Glen")
H.check(not up(popup(bob)) and bob.pickups == pickups + 1, "a trade with someone I owe nothing: no list, nothing moved")
finish(bob, false)

H.section("6. several copies, a stack, a full trade window, a busy cursor")
win(glen, "Ann", "Glen", BELT, "r10"); win(glen, "Ann", "Glen", BELT, "r11"); win(glen, "Ann", "Glen", ELIXIR, "r12")
glen.bags = { [3] = { link = RING.mine, bound = true }, [5] = { link = BELT.mine }, [6] = { link = BELT.mine }, [7] = { link = ELIXIR.mine, count = 5 } }
open(glen, "Ann")
local belts, elixirs = 0, 0
for _, s in pairs(glen.trade.mine) do
    if s.link == BELT.mine then belts = belts + 1 end
    if s.link == ELIXIR.mine then elixirs = elixirs + s.count end
end
H.check(traded(glen) == 3 and belts == 2 and elixirs == 1, "two wins of one item put both copies in, each in its own slot; one of the stack of five")
H.pump(0.5)
glen.fire("TRADE_ACCEPT_UPDATE", 1, 1)
finish(glen, true)
H.check(entry(glen, "r10").done == "trade" and entry(glen, "r11").done == "trade" and entry(glen, "r12").done == "trade", "all three done")
H.check(glen.bags[7] and glen.bags[7].count == 4 and entry(glen, "r4").done == nil, "four elixirs are still mine; the soulbound ring is still owed")
win(glen, "Ann", "Glen", GLOVES, "r13")
glen.bags[5] = { link = GLOVES.mine }
pickups = glen.pickups
local six = {}
for i = 1, 6 do six[i] = { link = JUNK.mine, count = 1 } end
open(glen, "Ann", six)
H.check(glen.pickups == pickups and sub(glen, popup(glen), GLOVES):find("No free trade slot"), "six slots taken: not picked up, and the list says why")
finish(glen, false)
local carried = { item = { link = JUNK.mine }, count = 1 }
glen.cursor = carried
open(glen, "Ann")
H.check(glen.pickups == pickups and glen.cursor == carried and traded(glen) == 0, "the player is carrying something: it is left on the cursor")
glen.cursor = nil
finish(glen, false); H.pump(3)

H.section("7. the winner has left the group")
H.world.members = { "Glen", "Bob" }; H.groupChanged()
open(glen, "Ann"); H.pump(0.5)
H.check(traded(glen) == 1 and glen.trade.mine[1].link == GLOVES.mine and says(glen, popup(glen), "You hold for Ann Vale"), "a trade with them still gets their item")
glen.fire("TRADE_ACCEPT_UPDATE", 1, 1)
finish(glen, true)
H.check(entry(glen, "r13").done == "trade", "and completes")
H.world.members = { "Glen", "Bob", "Ann" }; H.groupChanged()

H.section("8. /ffa trade: the ledger window")
H.pump(2)
win(glen, "Ann", "Glen", TUNIC, "r14")
glen.slash("trade")
local w = ledgerWindow(glen)
H.check(up(w) and says(glen, w, "You hold for others") and says(glen, w, "Others hold for you") and says(glen, w, "Settled"), "opens with its three lists")
H.check(sub(glen, w, RING):find("Ann Vale") and sub(glen, w, RING):find("soulbound"), "what I owe, to whom, and that it is soulbound: " .. sub(glen, w, RING))
H.check(sub(glen, w, TUNIC):find("not in your bags"), "an owed item that is not in my bags")
glen.bags[8] = { link = TUNIC.mine }
glen.fire("BAG_UPDATE_DELAYED")
H.check(sub(glen, w, TUNIC):find("in your bags") and not sub(glen, w, TUNIC):find("not in"), "follows the bags while open")
H.check(sub(glen, w, SPHERE):find("Bob Reed.* has it"), "what is owed to me, and by whom")
H.check(says(glen, w, "and %d+ more") and sub(glen, w, GLOVES):find("to .*Ann Vale.*traded"), "the latest settled hand-overs, the rest counted: " .. sub(glen, w, GLOVES))
press(glen, row(glen, w, SPHERE), "Done")
H.check(entry(glen, "r2").done == "hand" and sub(glen, w, SPHERE):find("from .*Bob Reed.*marked done"), "Done ticks a hand-over off by hand, and it moves to the settled ones")
H.check(says(glen, w, "An item you win that someone else looted"), "nothing is owed to me any more")
press(glen, row(glen, w, RING), "Drop")
H.check(entry(glen, "r4").done == "dropped" and sub(glen, w, RING):find("dropped"), "Drop gives up on one that cannot be traded")
glen.slash("trade")
H.check(not up(w), "/ffa trade again closes it")

H.section("9. switched off: only the window still works")
glen.slash("off")
pickups = glen.pickups
open(glen, "Ann"); H.pump(2)
H.check(glen.pickups == pickups and traded(glen) == 0 and not up(popup(glen)), "a trade with someone I owe: nothing moved, no list")
glen.fire("TRADE_ACCEPT_UPDATE", 1, 1)
glen.trade.mine[1] = { link = TUNIC.mine, count = 1, item = glen.bags[8] } -- put in by hand
finish(glen, true)
H.check(entry(glen, "r14").done == nil, "and nothing is ticked off")
glen.bags[8] = { link = TUNIC.mine }
glen.slash("trade")
H.check(up(w) and sub(glen, w, TUNIC):find("in your bags"), "/ffa trade still opens the window")
glen.slash("trade"); glen.slash("on"); H.pump(1)

H.section("10. the ledger survives a reload, and stays short")
local saved = glen.env.FFALootWheelDB
local again = H.newClient("Glen")
again.env.FFALootWheelDB = saved
again.fire("PLAYER_LOGIN"); H.pump(1)
H.check(ledger(again) == saved.trades and entry(again, "r14").done == nil and entry(again, "r1").done == "trade", "open and settled hand-overs are back")
H.check(H.has(again.out, "still holding 1 item for other players"), "and a line reminds me of what I still hold")
again.bags = { { link = TUNIC.mine } }
open(again, "Ann"); H.pump(0.5)
H.check(traded(again) == 1 and sub(again, popup(again), TUNIC):find("In the trade"), "a trade after the reload still puts the item in")
finish(again, false); H.pump(3)
for i = 1, 230 do table.insert(ledger(again), 1, { kind = "give", who = "Bob-Reed", link = JUNK.roll, key = JUNK.key, t = 5, roll = "old" .. i, done = "trade", doneAt = 5 }) end
win(again, "Ann", "Glen", HELM, "r30")
H.check(#ledger(again) == 200 and entry(again, "r14") and entry(again, "r30") and not entry(again, "old230") and entry(again, "old1"), "capped at 200: the oldest settled ones go, open ones stay")

H.section("11. real rolls end up in the ledgers of the two players involved")
local function found(client, kind, it)
    for _, t in ipairs(ledger(client)) do
        if t.kind == kind and t.key == it.key and not t.done then return t end
    end
end
local function agrees(it)
    local history = again.env.FFALootWheelDB.history
    local winner = history[#history].winner
    local gives, gets = found(bob, "give", it), found(again, "get", it)
    if history[#history].holder ~= "Bob-Reed" or ledger(again) == nil then return false, "no holder" end
    if winner == "Bob-Reed" then return not gives and not gets, winner end
    if winner == "Glen-Stone" then return gives and gives.who == winner and gets and gets.who == "Bob-Reed", winner end
    return gives and gives.who == winner and not gets, winner
end
local DROP, LATER = item(9400, "Sentinel Girdle"), item(9401, "Sentinel Cap")
H.pickup("Bob", DROP.roll); H.pump(14)
local ok, winner = agrees(DROP)
H.check(ok, "Bob picked it up and " .. tostring(winner) .. " won: Bob's ledger and the winner's say so")
H.world.bop[9401] = true -- only bind-on-pick-up items are rolled before anyone picks them up
again.loot = { { link = LATER.roll, quality = 2, guid = H.GUID .. "9" } }
again.fire("LOOT_READY"); H.pump(14)
H.check(not found(bob, "give", LATER) and not found(again, "get", LATER), "rolled while still on the corpse: nothing owed yet")
H.pickup("Bob", LATER.theirs); H.pump(1)
ok, winner = agrees(LATER)
H.check(ok, "Bob picks it up afterwards and " .. tostring(winner) .. " had won: now it is in the ledgers")

H.section("12. a login a day later closes what is still open")
local day = 24 * 3600
entry(again, "r30").t = math.floor(H.now()) - day - 60
win(again, "Ann", "Glen", BELT, "r31")
local before = entry(again, "r1").doneAt
local later = H.newClient("Glen")
later.env.FFALootWheelDB = again.env.FFALootWheelDB
later.fire("PLAYER_LOGIN"); H.pump(1)
H.check(entry(later, "r30").done == "expired", "a hand-over older than a day is closed as expired")
H.check(entry(later, "r31").done == nil, "one from today stays open")
H.check(entry(later, "r1").doneAt == before, "settled ones are left alone")
H.check(H.has(later.out, "1 hand%-over older than a day was taken off"), "and a line says so")
later.slash("trade")
H.check(sub(later, later.env.FFALootWheelTradeFrame, HELM):find("expired"), "the window lists it as expired under Settled")
later.slash("trade")

H.section("13. Drop beside the trade window, and Clear all")
local function openEntries(client)
    local n = 0
    for _, e in ipairs(ledger(client)) do if not e.done then n = n + 1 end end
    return n
end
win(later, "Glen", "Ann", CLOAK, "r32") -- Ann holds one for me too
open(later, "Ann"); H.pump(0.5)
local p = popup(later)
H.check(up(p) and button(row(later, p, BELT), "Drop") and button(row(later, p, CLOAK), "Drop"), "every line of the trade-side list has Drop")
press(later, row(later, p, BELT), "Drop")
H.check(entry(later, "r31").done == "dropped" and not row(later, p, BELT), "Drop settles it and the line goes")
press(later, row(later, p, CLOAK), "Drop")
H.check(entry(later, "r32").done == "dropped" and not row(later, p, CLOAK), "Drop works on what they hold for me too")
press(later, row(later, p, TUNIC), "Drop")
H.check(entry(later, "r14").done == "dropped" and not up(p), "nothing left to show: the list closes")
finish(later, false); H.pump(3)
win(later, "Ann", "Glen", BELT, "r33"); win(later, "Glen", "Bob", CLOAK, "r34")
local open0 = openEntries(later)
later.slash("trade")
local lw = ledgerWindow(later)
local clear = lw.clear
H.check(open0 >= 2 and clear.shown and clear.label.text == "Clear all", "the window has Clear all while something is open")
clear.scripts.OnClick(clear)
H.check(openEntries(later) == open0 and clear.label.text == "Sure?", "the first click only asks")
H.pump(5)
H.check(openEntries(later) == open0 and clear.label.text == "Clear all", "and the question lapses after a few seconds")
clear.scripts.OnClick(clear); H.pump(1); clear.scripts.OnClick(clear)
H.check(openEntries(later) == 0 and entry(later, "r33").done == "dropped" and entry(later, "r1").done == "trade", "two clicks drop every open one, settled ones untouched")
H.check(not clear.shown and says(later, lw, "Nothing%. An item you loot") and H.has(later.out, "Cleared " .. open0 .. " open hand%-overs"), "the lists are empty, the button is gone, a line says so")

H.finish()
