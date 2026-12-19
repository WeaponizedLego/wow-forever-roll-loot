-- Rolls: spotting drops, the leader deciding, every wheel stopping in the same place.
-- Party: Glen (leader, addon), Bob (addon), Ann (no addon).
local H = dofile("tests/harness.lua")
-- Angle of the winner's label on a client's wheel, measured from the pointer (top).
local function winnerOffset(client)
    local wheel = client.env.FFALootWheelFrame
    local history = client.env.FFALootWheelDB.history
    local winner = history[#history].winner:match("^[^-]+")
    local found
    local function walk(w)
        if w.kind == "FontString" and w.text == winner and w.point and w.point[2] then found = w end
        for _, c in ipairs(w.children) do walk(c) end
    end
    for _, f in ipairs(client.frames) do walk(f) end
    assert(found, "no label for winner " .. winner)
    local x, y = found.point[4], found.point[5]
    return math.atan(y, x) - math.pi / 2, x, y
end

local EPIC = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury, Blessed Blade of the Windseeker]|h|r"
local GREEN = "|cff1eff00|Hitem:2000::::::::60:::::|h[Green Thing]|h|r"
local GUID = "Creature-0-4444-0-11-12345-0000ABCDEF"

H.section("1. login, Free For All detected")
local glen, bob = H.newClient("Glen"), H.newClient("Bob")
for _, c in pairs(H.clients) do c.fire("PLAYER_LOGIN") end
H.pump(1)
H.check(glen.ns.active and bob.ns.active, "both clients active")
H.check(H.has(glen.out, "You are the leader"), "leader told they own the rolls")
H.check(H.has(bob.out, "Roll owner: .*Glen"), "member told who owns the rolls")
H.check(H.has(bob.out, "Group %(3%)") and H.has(bob.out, "Ann"), "group members listed, including Ann without addon")
H.pump(10)
H.check(not H.has(bob.out, "does not seem to have the addon"), "no false 'leader lacks addon' warning")

H.section("2. member sees an epic on a corpse: nothing yet; picks it up: one roll, both wheels stop on the same winner")
bob.loot = {
    { link = EPIC, quality = 4, guid = GUID },
    { link = "|cff9d9d9d|Hitem:1::::|h[Junk]|h|r", quality = 0, guid = GUID },
    { link = nil, quality = 0, type = 2, guid = GUID },
    { link = "|cff1eff00|Hitem:3::::|h[Quest Thing]|h|r", quality = 2, quest = true, guid = GUID },
}
bob.fire("LOOT_READY"); bob.fire("LOOT_OPENED")
H.pump(14)
H.check(#glen.env.FFALootWheelDB.history == 0 and #H.world.chat == 0, "only seeing it on the corpse rolls nothing")
H.pickup("Bob", EPIC)
H.pump(14)
local gh, bh = glen.env.FFALootWheelDB.history, bob.env.FFALootWheelDB.history
H.check(#gh == 1 and #bh == 1, "exactly one win recorded on each client (" .. #gh .. "/" .. #bh .. ")")
H.check(gh[1] and bh[1] and gh[1].winner == bh[1].winner and gh[1].link == EPIC, "same winner and item on both: " .. tostring(gh[1] and gh[1].winner))
H.check(#H.world.chat == 1 and H.world.chat[1].from == "Glen" and H.world.chat[1].text:find("wins"), "leader alone announced in party chat: " .. tostring(H.world.chat[1] and H.world.chat[1].text))
H.check(gh[1] and gh[1].holder == "Bob-Reed", "Bob is recorded as holding it: " .. tostring(gh[1] and gh[1].holder))
local go, gx, gy = winnerOffset(glen)
local bo, bx, by = winnerOffset(bob)
local half = math.pi / 3 -- three players: slices are 120 degrees
H.check(math.abs(go) < half and math.abs(bo) < half, string.format("winner's slice is under the pointer (%.1f deg off centre)", math.deg(go)))
H.check(math.abs(gx - bx) < 1e-6 and math.abs(gy - by) < 1e-6, "both wheels stopped at the identical position")

H.section("3. same corpse opened again by leader and member: no second roll")
glen.loot = { { link = EPIC, quality = 4, guid = GUID } }
glen.fire("LOOT_READY"); bob.fire("LOOT_READY")
H.pump(14)
H.check(#glen.env.FFALootWheelDB.history == 1 and #H.world.chat == 1, "still one win")

H.section("4. quality threshold: green ignored at 3, rolled at 2")
glen.slash("quality 3")
H.pickup("Ann", GREEN); H.pump(14)
H.check(#glen.env.FFALootWheelDB.history == 1, "green skipped while threshold is Rare")
glen.slash("quality 2")
H.pickup("Ann", GREEN); H.pump(14)
H.check(#glen.env.FFALootWheelDB.history == 2 and #bob.env.FFALootWheelDB.history == 2, "green rolled at Uncommon")

H.section("5. the leader's own bag/lockbox loot is not rolled")
local BOX = "|cffa335ee|Hitem:19020::::::::60:::::|h[Lockbox Trinket]|h|r"
glen.loot = { { link = BOX, quality = 4, guid = "Item-4444-0-4000000C12345678" } }
glen.fire("LOOT_READY"); H.pickup("Glen", BOX); H.pump(14)
H.check(#glen.env.FFALootWheelDB.history == 2, "container loot ignored")

H.section("6. very long item link still fits in a message")
local long = "|cffa335ee|Hitem:99999:" .. string.rep("1234:", 60) .. "|h[Long Bonus Item]|h|r"
bob.loot = { { link = long, quality = 4, guid = GUID .. "4" } }
bob.fire("LOOT_READY"); H.pickup("Bob", long); H.pump(14)
H.check(#glen.env.FFALootWheelDB.history == 3 and glen.env.FFALootWheelDB.history[3].link:find("Long Bonus Item"), "long link rolled once: " .. tostring(glen.env.FFALootWheelDB.history[3] and glen.env.FFALootWheelDB.history[3].link))

H.section("7. only the leader can roll")
local before = #H.world.addonMsgs
bob.slash("spin " .. EPIC); H.pump(14)
H.check(H.has(bob.out, "Only the group leader"), "member's /ffa spin refused")
bob.ns.Send("S;zz;1;1;500;4;6000;Bob-Reed;" .. EPIC); H.pump(14)
H.check(#glen.env.FFALootWheelDB.history == 3, "forged roll from a non-leader ignored")
glen.slash("spin " .. EPIC); H.pump(14)
H.check(#glen.env.FFALootWheelDB.history == 4 and #bob.env.FFALootWheelDB.history == 4, "leader's manual /ffa spin works")

H.section("8. two drops at once are played one after another")
H.pickup("Ann", EPIC); H.pickup("Ann", GREEN); H.pump(30)
H.check(#glen.env.FFALootWheelDB.history == 6 and #bob.env.FFALootWheelDB.history == 6, "both rolled")

H.section("9. loot method changed away from Free For All")
H.world.ffa = false
for _, c in pairs(H.clients) do c.fire("PARTY_LOOT_METHOD_CHANGED") end
H.pump(1)
H.check(not glen.ns.active and H.has(bob.out, "inactive"), "wheel inactive")
H.pickup("Ann", EPIC); H.pump(14)
H.check(#glen.env.FFALootWheelDB.history == 6, "no roll outside Free For All")

H.section("10. leadership passes to Bob")
H.world.ffa, H.world.leader = true, "Bob"
for _, c in pairs(H.clients) do c.fire("PARTY_LEADER_CHANGED") end
H.pump(1)
glen.loot = { { link = EPIC, quality = 4, guid = GUID .. "7" } }
glen.fire("LOOT_READY"); H.pickup("Glen", EPIC); H.pump(14)
H.check(#glen.env.FFALootWheelDB.history == 7 and H.world.chat[#H.world.chat].from == "Bob", "new leader owns and announces the roll")

H.section("11. commands run without errors")
for _, cmd in ipairs({ "", "status", "who", "history", "history 3", "announce off", "test", "show", "hide" }) do glen.slash(cmd) end
H.pump(14)
H.check(H.has(glen.out, "Demo: "), "demo spin finished")
H.check(H.has(glen.out, "Bob.*v" .. glen.ns.VERSION:gsub("%.", "%%.")) and H.has(glen.out, "Ann.*not found"), "/ffa who shows Bob has it and Ann does not")
H.check(#glen.env.FFALootWheelDB.history == 7, "demo spin not recorded")

local function wins() return #glen.env.FFALootWheelDB.history end
local CLOAK = "|cff1eff00|Hitem:5000::::::::60:::::|h[Ranger Cloak of the Eagle]|h|r"
local WHITE = "|cffffffff|Hitem:5001::::::::60:::::|h[Twilight Page]|h|r"

H.section("12. a member WITHOUT the addon picks up a green (leader is Bob now)")
local base, chats = wins(), #H.world.chat
H.pickup("Ann", CLOAK); H.pump(14)
H.check(wins() == base + 1 and #bob.env.FFALootWheelDB.history == base + 1, "rolled from the chat line alone")
local line = H.world.chat[#H.world.chat].text
H.check(#H.world.chat == chats + 1 and (line:find("Ann Vale looted it, please trade") or line:find("Ann Vale wins .* already in their bags")), "announcement says who holds it: " .. line)

H.section("13. white items, quest rewards and the leader's own lockbox do not roll")
base = wins()
H.pickup("Ann", WHITE); H.pickup("Ann", CLOAK, "item"); H.pickup("Bob", CLOAK); H.pump(14)
H.check(wins() == base, "no roll")

H.section("14. a member WITH the addon picks something up: loot line and report are one pick-up")
base = wins()
glen.loot = { { link = CLOAK, quality = 2, guid = GUID .. "20" } }
glen.fire("LOOT_READY"); H.pickup("Glen", CLOAK); H.pump(14)
H.check(wins() == base + 1, "seen, then picked up: one roll (" .. (wins() - base) .. ")")
H.check(H.world.chat[#H.world.chat].text:find("Glen Stone looted it") or H.world.chat[#H.world.chat].text:find("already in their bags"), "holder named: " .. H.world.chat[#H.world.chat].text)
base = wins()
H.pickup("Glen", CLOAK); glen.fire("LOOT_READY"); H.pump(14)
H.check(wins() == base + 1, "auto-loot, the loot line before the window: one roll (" .. (wins() - base) .. ")")
base = wins()
local HELM = H.link(9310, "Glyphed Helm", 2)
glen.loot = { { link = HELM, quality = 2, guid = GUID .. "21" } }
glen.fire("LOOT_READY")
glen.fire("CHAT_MSG_LOOT", "You receive loot: " .. HELM .. ".", "", "", "", "") -- the leader is too far away to see it
H.pump(14)
H.check(wins() == base + 1 and bob.env.FFALootWheelDB.history[wins()].holder == "Glen-Stone", "the leader missed the loot line: the report alone rolls it")

H.section("15. bind on pick-up: rolled while still on the corpse, once")
local BOP = "|cffa335ee|Hitem:19030::::::::60:::::|h[Ring of the Bound]|h|r"
H.world.bop[19030] = true
base = wins()
glen.loot = { { link = BOP, quality = 4, guid = GUID .. "22" } }
glen.fire("LOOT_READY"); glen.fire("LOOT_OPENED"); H.pump(14)
H.check(wins() == base + 1, "rolled as soon as a member saw it (" .. (wins() - base) .. ")")
H.check(H.world.chat[#H.world.chat].text:find("go loot it"), "announced as still on the corpse")
bob.loot = { { link = BOP, quality = 4, guid = GUID .. "22" } }
bob.fire("LOOT_READY"); H.pump(14)
H.check(wins() == base + 1, "the leader opening the same corpse does not roll it again")
H.pickup("Ann", BOP); H.pump(14)
H.check(wins() == base + 1, "the winner's pick-up later does not roll it again")
H.check(glen.env.FFALootWheelDB.history[wins()].holder == "Ann-Vale", "and the pick-up says who has it now")
H.pump(60) -- a sighting within a minute of a pick-up is taken for that item, reported late
base = wins()
glen.loot = { { link = BOP, quality = 4, guid = GUID .. "23" }, { link = BOP, quality = 4, guid = GUID .. "23" } }
glen.fire("LOOT_READY"); H.pump(30)
H.check(wins() == base + 2, "two copies on one corpse: two rolls (" .. (wins() - base) .. ")")

H.section("16. /ffa debug")
bob.slash("debug 5"); glen.slash("debug")
H.check(H.has(bob.out, "loot method: 0") and H.has(bob.out, "roll .*winner"), "debug prints state and the log")

H.section("17. crafting materials are not rolled unless the leader turns them on")
local MAT = "|cff1eff00|Hitem:7000::::::::60:::::|h[Bolt of Mageweave]|h|r"
local REAGENT = "|cff0070dd|Hitem:7001::::::::60:::::|h[Essence of Air]|h|r"
base = wins()
H.pickup("Ann", MAT); H.pickup("Ann", REAGENT); H.pump(14)
H.check(wins() == base, "materials picked up are skipped")
H.check(H.has(bob.ns.debugLog, "skipped, crafting material"), "the skip is in the debug log")
H.pickup("Ann", MAT); H.pickup("Ann", CLOAK); H.pump(14)
H.check(wins() == base + 1 and glen.env.FFALootWheelDB.history[wins()].link == CLOAK, "gear picked up alongside still rolls")
bob.slash("materials on"); base = wins()
H.pickup("Ann", MAT); H.pump(14)
H.check(wins() == base + 1, "rolled after /ffa materials on")

H.section("18. the window closes 2 seconds after the win, and stays open between queued spins")
H.pump(5)
glen.slash("test"); H.pump(1)
H.check(glen.env.FFALootWheelFrame:IsShown(), "open while spinning")
H.pump(6.5)
H.check(glen.env.FFALootWheelFrame:IsShown(), "still open 1.5 s after the win")
H.pump(1)
H.check(not glen.env.FFALootWheelFrame:IsShown(), "closed 2.5 s after the win")
glen.slash("test"); glen.slash("test"); H.pump(8.5)
H.check(glen.env.FFALootWheelFrame:IsShown(), "stays open for the second queued spin")
H.pump(8)
H.check(not glen.env.FFALootWheelFrame:IsShown(), "closed after the last one")

H.section("19. one item seen by players whose links for it differ: one roll")
-- Seen in real play: the game writes an item's link differently for each player.
base = wins()
glen.loot = { { link = H.link(9289, "Field Plate Boots of Defense", 2, 1485), quality = 2, guid = GUID .. "40" } }
bob.loot = { { link = H.link(9289, "Field Plate Boots of Defense", 2, 1487), quality = 2, guid = GUID .. "40" } }
glen.fire("LOOT_READY"); bob.fire("LOOT_READY"); H.pump(20)
H.check(wins() == base, "seen by two: no roll yet")
H.pickup("Ann", H.link(9289, "Field Plate Boots of Defense", 2, 1489)); H.pump(20)
H.check(wins() == base + 1, "picked up by a third player: rolled once (" .. (wins() - base) .. ")")
H.world.bop[9291], H.world.bop[9290] = true, true
base = wins()
glen.loot = { { link = H.link(9291, "Mistscape Stave", 2, 1485), quality = 2, guid = GUID .. "42" } }
bob.loot = { { link = H.link(9291, "Mistscape Stave", 2, 1487), quality = 2, guid = GUID .. "42" } }
glen.fire("LOOT_READY"); bob.fire("LOOT_READY"); H.pump(20)
H.pickup("Ann", H.link(9291, "Mistscape Stave", 2, 1489)); H.pump(20)
H.check(wins() == base + 1, "bind on pick-up seen by two, then picked up: once (" .. (wins() - base) .. ")")
base = wins()
H.pickup("Ann", H.link(9290, "Aurora Sphere", 2, 1489))
glen.loot = { { link = H.link(9290, "Aurora Sphere", 2, 1485), quality = 2, guid = GUID .. "41" } }
bob.loot = { { link = H.link(9290, "Aurora Sphere", 2, 1487), quality = 2, guid = GUID .. "41" } }
glen.fire("LOOT_READY"); bob.fire("LOOT_READY"); H.pump(20)
H.check(wins() == base + 1, "bind on pick-up picked up by a third player, then seen by two: still once (" .. (wins() - base) .. ")")

H.section("20. wins carry their party session, holder and roll id")
local last = bob.env.FFALootWheelDB.history[wins()]
H.check(last.session == bob.ns.SessionId() and last.session >= 1, "stamped with the session in progress")
H.check(last.holder == "Ann-Vale" and type(last.id) == "string", "holder and roll id recorded")
H.check(#bob.ns.SessionHistory() == wins(), "the session's wins can be listed")
local sessionBefore = bob.ns.SessionId()
H.world.members = { "Bob" }; H.groupChanged()
H.world.members = { "Glen", "Bob", "Ann" }; H.groupChanged()
H.check(bob.ns.SessionId() == sessionBefore + 1 and #bob.ns.SessionHistory() == 0, "leaving and joining a group starts a new session")

H.section("21. switched off by the player: nothing is rolled, shown or recorded")
H.world.leader = "Glen"; H.groupChanged()
bob.slash("off")
H.check(not bob.ns.active and not bob.ns.IsEnabled() and H.has(bob.out, "Switched .*off"), "member switched off and told so")
local bobWins = #bob.env.FFALootWheelDB.history
base = wins()
H.pickup("Ann", H.link(9300, "Glyphed Belt", 2)); H.pump(14)
H.check(wins() == base + 1, "the leader still rolls for the rest of the group")
H.check(#bob.env.FFALootWheelDB.history == bobWins and not bob.env.FFALootWheelFrame:IsShown(), "the switched-off member sees and records nothing")
glen.slash("off"); base = wins()
H.pickup("Ann", H.link(9301, "Aurora Bracers", 2)); H.pump(14)
H.check(wins() == base, "a switched-off leader rolls nothing")
glen.slash("toggle"); bob.slash("on"); H.pump(1)
H.check(glen.ns.active and bob.ns.active, "switched back on")
base = wins()
H.pickup("Ann", H.link(9302, "Mistscape Stave", 2)); H.pump(14)
H.check(wins() == base + 1 and #bob.env.FFALootWheelDB.history == bobWins + 1, "rolling again for everyone")

H.section("22. the blacklist: an item the leader never wants rolled")
local BELT = H.link(9320, "Ironweave Belt", 2)
glen.slash("blacklist " .. BELT)
H.check(glen.ns.IsBlacklisted(BELT) and H.has(glen.out, "Blacklisted .*Ironweave Belt"), "blacklisted, and told so")
glen.slash("blacklist " .. BELT)
H.check(H.has(glen.out, "already blacklisted"), "blacklisting it twice says so")
base = wins()
H.pickup("Ann", H.link(9320, "Ironweave Belt", 2, 1489)); H.pump(14)
H.check(wins() == base and H.has(glen.ns.debugLog, "skipped, blacklisted"), "not rolled, written another way too, and the skip is logged")
glen.slash("blacklist")
H.check(H.has(glen.out, "Never rolled %(1%)") and H.has(glen.out, "1%. .*Ironweave Belt"), "/ffa blacklist lists it, numbered")
glen.slash("unblacklist 1")
H.check(not glen.ns.IsBlacklisted(BELT) and H.has(glen.out, "is rolled again"), "/ffa unblacklist 1 takes it off")
H.pickup("Ann", BELT); H.pump(14)
H.check(wins() == base + 1, "rolled again")
glen.slash("unblacklist 1")
H.check(H.has(glen.out, "not on the blacklist"), "taking off what is not there says so")

H.finish()
