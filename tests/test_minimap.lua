-- The minimap button: switching the addon off and on with a click, the state it shows,
-- its tooltip, dragging it around the minimap, and what is saved.
-- Party: Glen (leader), Bob, Ann, all with the addon. Ann logs in with saved settings.
local H = dofile("tests/harness.lua")

-- The minimap is 140 wide with its centre at 500, 500. The mouse, the Shift key and the
-- minimap's shape and scale are set per client; tooltip lines are collected in client.tip.
H.extend(function(client, env)
    client.cursor, client.mapScale, client.shift, client.shape, client.tip = { x = 0, y = 0 }, 1, false, nil, {}
    local map = env.Minimap
    map.GetWidth = function() return 140 end
    map.GetHeight = function() return 140 end
    map.GetCenter = function() return 500, 500 end
    map.GetEffectiveScale = function() return client.mapScale end
    env.GetMinimapShape = function() return client.shape or "ROUND" end
    env.GetCursorPosition = function() return client.cursor.x, client.cursor.y end
    env.IsShiftKeyDown = function() return client.shift end
    local tip = env.GameTooltip
    tip.SetOwner = function(_, owner) client.tip, client.tipOwner = {}, owner end
    tip.AddLine = function(_, text) client.tip[#client.tip + 1] = text end
    tip.Hide = function() client.tip, client.tipOwner = {}, nil end
end)

local glen, bob, ann = H.newClient("Glen"), H.newClient("Bob"), H.newClient("Ann")
ann.env.FFALootWheelDB = { minimap = { angle = 90, hide = true } }
H.login()

local function button(client) return client.env.FFALootWheelMinimapButton end
local function click(client, mouseButton) button(client).scripts.OnClick(button(client), mouseButton or "LeftButton", false) end
local function state(client) return client.ns.MinimapButton.State() end
local function struck(client) return button(client).stroke[1]:IsShown() and button(client).stroke[2]:IsShown() end
local function at(client) local p = button(client).point; return p[4], p[5] end
local function near(a, b) return math.abs(a - b) < 0.01 end
local function wins(client) return #client.env.FFALootWheelDB.history end
-- Which /ffa commands a client's button ran. The windows themselves are other parts' business.
local function record(client)
    local ran = {}
    client.env.SlashCmdList["FFALOOTWHEEL"] = function(input) ran[#ran + 1] = input end
    return ran
end
local function drag(client, x, y)
    local b = button(client)
    b.scripts.OnDragStart(b)
    client.cursor.x, client.cursor.y = x, y
    H.pump(0.1)
    b.scripts.OnDragStop(b)
end

H.section("1. the button is on the minimap and shows the addon rolling")
local b = button(glen)
H.check(b ~= nil and b.parent == glen.env.Minimap, "the button is a child of the minimap itself")
H.check(b:IsShown() and glen.env.FFALootWheelDB.minimap.hide == false, "shown by default")
local x, y = at(glen)
H.check(b.point[2] == glen.env.Minimap and near(x, 75 * math.cos(math.rad(210))) and near(y, 75 * math.sin(math.rad(210))),
    string.format("placed on the round minimap's edge at the default angle (%.1f, %.1f)", x, y))
H.check(glen.ns.active and state(glen) == "active" and b.state == "active" and not struck(glen), "in a Free For All group: active, no stroke")
local before = b.spokes[1].endPoint[4]
H.pump(1)
H.check(b.spokes[1].endPoint[4] ~= before, "the little wheel turns while rolling")

H.section("2. left-click switches the addon off in a Free For All group, and back on")
click(bob)
H.check(not bob.ns.IsEnabled() and not bob.ns.active and bob.env.FFALootWheelDB.enabled == false, "switched off and inactive, and saved")
H.check(state(bob) == "off" and button(bob).state == "off" and struck(bob), "the button shows off, with the stroke through it")
H.check(H.has(bob.out, "Switched .*off"), "told so in chat")
local bobWins, glenWins = wins(bob), wins(glen)
H.pickup("Ann", H.link(9400, "Glyphed Belt", 2)); H.pump(14)
H.check(wins(glen) == glenWins + 1, "the leader still rolls for the others")
H.check(wins(bob) == bobWins and not (bob.env.FFALootWheelFrame and bob.env.FFALootWheelFrame:IsShown()), "the switched-off member sees and records nothing")
before = button(bob).spokes[1].endPoint[4]
H.pump(1)
H.check(button(bob).spokes[1].endPoint[4] == before, "the little wheel stands still while off")
click(bob)
H.check(bob.ns.IsEnabled() and bob.ns.active and state(bob) == "active" and not struck(bob), "a second click switches it back on: active again")
H.pickup("Ann", H.link(9401, "Aurora Bracers", 2)); H.pump(14)
H.check(wins(bob) == bobWins + 1, "and the next drop is rolled for them again")
click(glen); H.pickup("Ann", H.link(9402, "Mistscape Stave", 2)); H.pump(14)
H.check(not glen.ns.active and wins(glen) == glenWins + 2, "a leader who clicks it off rolls nothing")
click(glen)
H.check(glen.ns.active, "the leader is back on")

H.section("3. the tooltip says the state in words")
local function tipText(client)
    local parts = {}
    for _, line in ipairs(client.ns.MinimapButton.TooltipLines()) do parts[#parts + 1] = line[1] end
    return table.concat(parts, "\n")
end
H.check(tipText(glen):find("^FFA Loot Wheel\n") and tipText(glen):find("Active") and tipText(glen):find("You lead the group"), "leader: active, owns the rolls")
H.check(tipText(bob):find("Roll owner: .*Glen"), "member: who owns the rolls")
H.check(tipText(glen):find("Left%-click.*switch it off") and tipText(glen):find("Right%-click") and tipText(glen):find("Shift%-click") and tipText(glen):find("Drag"), "one line per action")
b.scripts.OnEnter(b)
H.check(glen.tipOwner == b and glen.tip[1] == "FFA Loot Wheel" and H.has(glen.tip, "Active"), "shown on hover")
click(glen)
H.check(H.has(glen.tip, "Switched off") and H.has(glen.tip, "switch it on") and not H.has(glen.tip, "Active"), "an open tooltip follows a click: switched off")
click(glen)
H.check(H.has(glen.tip, "Active"), "and back")
b.scripts.OnLeave(b)
H.check(#glen.tip == 0 and glen.tipOwner == nil, "gone when the mouse leaves")

H.section("4. switched on without a Free For All group: idle, and why")
H.world.ffa = false; H.groupChanged()
H.check(state(glen) == "idle" and b.state == "idle" and not struck(glen), "group without Free For All: idle, no stroke")
H.check(tipText(glen):find("Idle") and tipText(glen):find("not Free For All"), "the tooltip gives the reason")
click(glen)
H.check(state(glen) == "off" and struck(glen) and H.has(glen.out, "It stays off"), "can be switched off outside Free For All too")
H.world.ffa = true; H.groupChanged()
H.check(not glen.ns.active and state(glen) == "off", "and then stays off when the group goes Free For All")
click(glen)
H.check(glen.ns.active and state(glen) == "active", "until it is clicked on again")
local members = H.world.members
H.world.members = { "Glen" }; H.groupChanged()
H.check(state(glen) == "idle" and tipText(glen):find("not in a group"), "alone: idle, not in a group")
H.world.members = members; H.groupChanged()
H.check(state(glen) == "active", "active again in the group")

H.section("5. right-click opens the history, shift-click the trade window")
local ran = record(glen)
click(glen, "RightButton")
H.check(#ran == 1 and ran[1] == "history" and glen.ns.IsEnabled(), "right-click runs /ffa history and switches nothing")
glen.shift = true
click(glen); click(glen, "RightButton")
glen.shift = false
H.check(#ran == 3 and ran[2] == "trade" and ran[3] == "trade" and glen.ns.IsEnabled(), "shift-click runs /ffa trade and switches nothing")

H.section("6. dragging moves it around the edge; the angle is saved")
drag(glen, 600, 600)
x, y = at(glen)
H.check(near(glen.env.FFALootWheelDB.minimap.angle, 45), "dragged to the upper right: 45 degrees saved")
H.check(near(x, 75 * math.cos(math.rad(45))) and near(y, 75 * math.sin(math.rad(45))), string.format("the button is there (%.1f, %.1f)", x, y))
click(glen)
H.check(glen.ns.IsEnabled(), "letting go of a drag does not count as a click")
H.pump(0.5)
drag(glen, 300, 500)
H.check(near(glen.env.FFALootWheelDB.minimap.angle, 180), "dragged to the left: 180 degrees")
glen.mapScale = 2
drag(glen, 1000, 600)
glen.mapScale = 1
H.check(near(glen.env.FFALootWheelDB.minimap.angle, 270), "the mouse position is read in the minimap's own scale: 270 degrees")
H.pump(0.5)
click(glen)
H.check(not glen.ns.IsEnabled() and state(glen) == "off", "a plain click still works after dragging")
click(glen)
H.check(glen.ns.active, "and back on")

H.section("7. a square minimap: the button runs along the straight edge")
glen.shape = "SQUARE"
drag(glen, 700, 600) -- right side, a little up
x, y = at(glen)
H.check(near(x, 75) and y > 0 and y < 75, string.format("on the right edge, not on a circle (%.1f, %.1f)", x, y))
H.pump(0.5); drag(glen, 600, 600)
x, y = at(glen)
H.check(x > 60 and x <= 75 and near(x, y), string.format("in the corner (%.1f, %.1f)", x, y))
glen.shape = "CORNER-TOPLEFT" -- only the top left quarter is round
H.pump(0.5); drag(glen, 400, 600)
x, y = at(glen)
H.check(near(x, -75 * math.cos(math.rad(45))) and near(y, 75 * math.sin(math.rad(45))), "a round quarter of a mixed shape is followed round")
glen.shape = nil

H.section("8. saved position and visibility are restored, and /ffa minimap hides and shows")
local a = button(ann)
x, y = at(ann)
H.check(not a:IsShown() and near(x, 0) and near(y, 75), "logged in with saved settings: hidden, at the top")
ann.slash("minimap")
H.check(a:IsShown() and ann.env.FFALootWheelDB.minimap.hide == false and H.has(ann.out, "Minimap button shown"), "/ffa minimap shows it, and that is saved")
ann.slash("minimap")
H.check(not a:IsShown() and ann.env.FFALootWheelDB.minimap.hide == true and H.has(ann.out, "Minimap button hidden"), "/ffa minimap hides it again")
a:Show(); a.scripts.OnShow(a) -- another addon showing every child of the minimap
H.check(not a:IsShown(), "a hidden button does not come back when something else shows it")
ann.slash("minimap show"); ann.slash("minimap show")
H.check(a:IsShown(), "/ffa minimap show always shows")
ann.slash("")
H.check(H.has(ann.out, "/ffa minimap %- "), "listed in the help")
drag(ann, 500, 300)
H.pump(0.5); click(ann)
local saved = ann.env.FFALootWheelDB
H.check(saved.enabled == false and near(saved.minimap.angle, 270), "switched off and moved to the bottom before a reload")
local again = H.newClient("Ann")
again.env.FFALootWheelDB = saved
again.fire("PLAYER_LOGIN"); H.pump(1)
x, y = at(again)
H.check(button(again):IsShown() and near(x, 0) and near(y, -75), "after the reload the button is where it was left")
H.check(not again.ns.active and state(again) == "off" and struck(again), "and the addon is still switched off, in a Free For All group")
click(again)
H.check(again.ns.active and state(again) == "active", "one click brings it back")

H.section("9. settings that are not what they should be are repaired")
local odd = H.newClient("Bob")
odd.env.FFALootWheelDB = { minimap = "yes" }
odd.fire("PLAYER_LOGIN"); H.pump(1)
H.check(odd.env.FFALootWheelDB.minimap.angle == 210 and button(odd):IsShown(), "a broken setting falls back to the default place, shown")

H.finish()
