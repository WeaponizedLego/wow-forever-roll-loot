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

H.section("2. member loots an epic: leader rolls, both wheels stop on the same winner")
bob.loot = {
    { link = EPIC, quality = 4, guid = GUID },
    { link = "|cff9d9d9d|Hitem:1::::|h[Junk]|h|r", quality = 0, guid = GUID },
    { link = nil, quality = 0, type = 2, guid = GUID },
    { link = "|cff1eff00|Hitem:3::::|h[Quest Thing]|h|r", quality = 2, quest = true, guid = GUID },
}
bob.fire("LOOT_READY"); bob.fire("LOOT_OPENED")
H.pump(14)
local gh, bh = glen.env.FFALootWheelDB.history, bob.env.FFALootWheelDB.history
H.check(#gh == 1 and #bh == 1, "exactly one win recorded on each client (" .. #gh .. "/" .. #bh .. ")")
H.check(gh[1] and bh[1] and gh[1].winner == bh[1].winner and gh[1].link == EPIC, "same winner and item on both: " .. tostring(gh[1] and gh[1].winner))
H.check(#H.world.chat == 1 and H.world.chat[1].from == "Glen" and H.world.chat[1].text:find("wins"), "leader alone announced in party chat: " .. tostring(H.world.chat[1] and H.world.chat[1].text))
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
bob.loot = { { link = GREEN, quality = 2, guid = GUID .. "2" } }
bob.fire("LOOT_READY"); H.pump(14)
H.check(#glen.env.FFALootWheelDB.history == 1, "green skipped while threshold is Rare")
glen.slash("quality 2")
bob.loot = { { link = GREEN, quality = 2, guid = GUID .. "3" } }
bob.fire("LOOT_READY"); H.pump(14)
H.check(#glen.env.FFALootWheelDB.history == 2 and #bob.env.FFALootWheelDB.history == 2, "green rolled at Uncommon")

H.section("5. bag/lockbox loot is not rolled")
bob.loot = { { link = EPIC, quality = 4, guid = "Item-4444-0-4000000C12345678" } }
bob.fire("LOOT_READY"); H.pump(14)
H.check(#glen.env.FFALootWheelDB.history == 2, "container loot ignored")

H.section("6. very long item link still fits in a message")
local long = "|cffa335ee|Hitem:99999:" .. string.rep("1234:", 60) .. "|h[Long Bonus Item]|h|r"
bob.loot = { { link = long, quality = 4, guid = GUID .. "4" } }
bob.fire("LOOT_READY"); H.pump(14)
H.check(#glen.env.FFALootWheelDB.history == 3 and glen.env.FFALootWheelDB.history[3].link:find("Long Bonus Item"), "long link rolled: " .. tostring(glen.env.FFALootWheelDB.history[3] and glen.env.FFALootWheelDB.history[3].link))

H.section("7. only the leader can roll")
local before = #H.world.addonMsgs
bob.slash("spin " .. EPIC); H.pump(14)
H.check(H.has(bob.out, "Only the group leader"), "member's /ffa spin refused")
bob.ns.Send("S;zz;1;1;500;4;6000;Bob-Reed;" .. EPIC); H.pump(14)
H.check(#glen.env.FFALootWheelDB.history == 3, "forged roll from a non-leader ignored")
glen.slash("spin " .. EPIC); H.pump(14)
H.check(#glen.env.FFALootWheelDB.history == 4 and #bob.env.FFALootWheelDB.history == 4, "leader's manual /ffa spin works")

H.section("8. two drops at once are played one after another")
bob.loot = { { link = EPIC, quality = 4, guid = GUID .. "5" }, { link = GREEN, quality = 2, guid = GUID .. "5" } }
bob.fire("LOOT_READY"); H.pump(30)
H.check(#glen.env.FFALootWheelDB.history == 6 and #bob.env.FFALootWheelDB.history == 6, "both rolled")

H.section("9. loot method changed away from Free For All")
H.world.ffa = false
for _, c in pairs(H.clients) do c.fire("PARTY_LOOT_METHOD_CHANGED") end
H.pump(1)
H.check(not glen.ns.active and H.has(bob.out, "inactive"), "wheel inactive")
bob.loot = { { link = EPIC, quality = 4, guid = GUID .. "6" } }
bob.fire("LOOT_READY"); H.pump(14)
H.check(#glen.env.FFALootWheelDB.history == 6, "no roll outside Free For All")

H.section("10. leadership passes to Bob")
H.world.ffa, H.world.leader = true, "Bob"
for _, c in pairs(H.clients) do c.fire("PARTY_LEADER_CHANGED") end
H.pump(1)
glen.loot = { { link = EPIC, quality = 4, guid = GUID .. "7" } }
glen.fire("LOOT_READY"); H.pump(14)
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

H.section("14. a member WITH the addon and auto-loot: corpse report and chat line are one drop")
base = wins()
glen.loot = { { link = CLOAK, quality = 2, guid = GUID .. "20" } }
H.pickup("Glen", CLOAK); glen.fire("LOOT_READY"); H.pump(14)
H.check(wins() == base + 1, "chat line first, then corpse report: one roll (" .. (wins() - base) .. ")")
base = wins()
glen.loot = { { link = CLOAK, quality = 2, guid = GUID .. "21" } }
glen.fire("LOOT_READY"); H.pickup("Glen", CLOAK); H.pump(14)
H.check(wins() == base + 1, "corpse report first, then chat line: one roll (" .. (wins() - base) .. ")")
H.check(H.world.chat[#H.world.chat].text:find("Glen Stone looted it") or H.world.chat[#H.world.chat].text:find("already in their bags"), "holder named: " .. H.world.chat[#H.world.chat].text)

H.section("15. item left on the corpse, picked up by the winner later: no second roll")
base = wins()
glen.loot = { { link = EPIC, quality = 4, guid = GUID .. "22" } }
glen.fire("LOOT_READY"); H.pump(14)
H.check(H.world.chat[#H.world.chat].text:find("go loot it"), "announced as still on the corpse")
H.pickup("Ann", EPIC); H.pump(14)
H.check(wins() == base + 1, "one roll in total")

H.section("16. /ffa debug")
bob.slash("debug 5"); glen.slash("debug")
H.check(H.has(bob.out, "loot method: 0") and H.has(bob.out, "roll .*winner"), "debug prints state and the log")

H.section("17. crafting materials are not rolled unless the leader turns them on")
local MAT = "|cff1eff00|Hitem:7000::::::::60:::::|h[Bolt of Mageweave]|h|r"
local REAGENT = "|cff0070dd|Hitem:7001::::::::60:::::|h[Essence of Air]|h|r"
base = wins()
glen.loot = { { link = MAT, quality = 2, guid = GUID .. "30" }, { link = REAGENT, quality = 3, guid = GUID .. "30" } }
glen.fire("LOOT_READY"); H.pickup("Ann", MAT); H.pickup("Ann", REAGENT); H.pump(14)
H.check(wins() == base, "materials skipped from the corpse and from chat lines")
H.check(H.has(bob.ns.debugLog, "skipped, crafting material"), "the skip is in the debug log")
glen.loot = { { link = MAT, quality = 2, guid = GUID .. "31" }, { link = CLOAK, quality = 2, guid = GUID .. "31" } }
glen.fire("LOOT_READY"); H.pump(14)
H.check(wins() == base + 1 and glen.env.FFALootWheelDB.history[wins()].link == CLOAK, "gear on the same corpse still rolls")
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

H.section("19. one corpse opened by two players whose links for the item differ: one roll")
-- Seen in real play: the game writes an item's link differently for each player.
base = wins()
glen.loot = { { link = H.link(9289, "Field Plate Boots of Defense", 2, 1485), quality = 2, guid = GUID .. "40" } }
bob.loot = { { link = H.link(9289, "Field Plate Boots of Defense", 2, 1487), quality = 2, guid = GUID .. "40" } }
glen.fire("LOOT_READY"); bob.fire("LOOT_READY"); H.pump(20)
H.check(wins() == base + 1, "rolled once (" .. (wins() - base) .. ")")
base = wins()
H.pickup("Ann", H.link(9290, "Aurora Sphere", 2, 1489))
glen.loot = { { link = H.link(9290, "Aurora Sphere", 2, 1485), quality = 2, guid = GUID .. "41" } }
bob.loot = { { link = H.link(9290, "Aurora Sphere", 2, 1487), quality = 2, guid = GUID .. "41" } }
glen.fire("LOOT_READY"); bob.fire("LOOT_READY"); H.pump(20)
H.check(wins() == base + 1, "picked up by a third player, then seen by two: still once (" .. (wins() - base) .. ")")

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

H.finish()
