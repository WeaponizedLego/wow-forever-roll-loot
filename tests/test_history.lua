-- The history window: shares per player, members without wins, this run against
-- everything on record, live updates, folding, scrolling and the empty states.
-- Party: Glen (leader, addon), Bob and Ann (no addon). Wins are written straight into
-- the history with ns.AddHistory, so the test decides who won what.
local H = dofile("tests/harness.lua")

local function item(i, quality) return H.link(6000 + i, "Trinket " .. i, quality or 3) end

local function window(client) return client.env.FFALootWheelHistoryFrame end

-- Is `w` the window or inside it, with nothing on the way hidden?
local function onScreen(client, w)
    local root = window(client)
    while w do
        if not w.shown then return false end
        if w == root then return true end
        w = rawget(w, "parent") -- rawget: a field a mock widget lacks reads as a method
    end
    return false
end

-- The texts one frame shows. Like H.texts, but a widget that never got a text is left
-- out (its missing field reads as a method, which H.texts takes for a text).
local function textsOf(frame)
    local found = {}
    for _, t in ipairs(H.texts(nil, frame)) do
        if type(t) == "string" then found[#found + 1] = t end
    end
    return found
end

-- Every frame of the window that is on screen, with the texts it shows.
local function parts(client)
    local found = {}
    if not window(client) then return found end
    for _, f in ipairs(client.frames) do
        if onScreen(client, f) then found[#found + 1] = { frame = f, texts = textsOf(f) } end
    end
    return found
end

-- Does the window show `text` anywhere? (plain text, not a pattern)
local function sees(client, text)
    for _, part in ipairs(parts(client)) do
        for _, t in ipairs(part.texts) do
            if t:find(text, 1, true) then return true end
        end
    end
    return false
end

-- The players' blocks from top to bottom, each as "count line | name".
local function blocks(client)
    local list = {}
    for _, part in ipairs(parts(client)) do
        local f = part.frame
        -- Item lines live in the list too; they carry a link, a block does not.
        if f.parent == window(client).content and f.kind == "Frame" and not rawget(f, "link") and #part.texts == 2 and rawget(f, "point") then
            list[#list + 1] = { y = f.point[5], text = table.concat(part.texts, " | ") }
        end
    end
    table.sort(list, function(a, b) return a.y > b.y end)
    local texts = {}
    for i, block in ipairs(list) do texts[i] = block.text end
    return texts
end

-- The block of one player, or "" when they are not listed.
local function block(client, name)
    for _, text in ipairs(blocks(client)) do
        if text:find("| " .. name, 1, true) then return text end
    end
    return ""
end

-- The names in the order the window lists them.
local function order(client)
    local names = {}
    for i, text in ipairs(blocks(client)) do names[i] = text:match("| (.+)$") end
    return table.concat(names, ", ")
end

-- The "+N more" / "show fewer" line that is on screen (there is one player with many items in these tests).
local function moreButton(client)
    for _, part in ipairs(parts(client)) do
        if part.frame.kind == "Button" and part.frame.parent == window(client).content then return part.frame, part.texts[1] end
    end
end

local function win(client, name, link)
    return client.ns.AddHistory(name .. "-" .. H.SURNAMES[name], link)
end

H.section("1. /ffa history opens a window and closes it again; an empty run says so")
local glen = H.newClient("Glen")
-- Wins from before this version: no session on them.
glen.env.FFALootWheelDB = { history = {
    { t = 700000, winner = "Dee-Holt", link = H.link(4000, "Old Helm", 3) },
    { t = 700100, winner = "Dee-Holt", link = H.link(4001, "Old Belt", 2) },
    { t = 700200, winner = "Bob-Reed", link = H.link(4002, "Old Ring", 2) },
} }
H.login()
H.check(window(glen) == nil, "no window is built before it is asked for")
glen.slash("history")
H.check(window(glen) and window(glen):IsShown(), "the window is open")
H.check(sees(glen, "Loot This Run"), "its heading names this run")
H.check(sees(glen, "Nothing rolled yet") and sees(glen, "Earlier wins are under All time."), "empty state, pointing at the earlier wins")
H.check(#blocks(glen) == 0 and not sees(glen, "Dee Holt") and not sees(glen, "Ann Vale"), "no players are listed, old wins are not counted to this run")
glen.slash("history")
H.check(not window(glen):IsShown(), "a second /ffa history closes it")

H.section("2. it fills in live: counts and shares per player, members with no wins")
glen.slash("history")
win(glen, "Glen", H.link(5000, "Ranger Cloak", 2))
win(glen, "Glen", item(1))
win(glen, "Bob", item(2))
H.check(order(glen) == "Glen Stone, Bob Reed, Ann Vale", "most wins first, then the member with none: " .. order(glen))
H.check(block(glen, "Glen Stone"):find("2 items  ·  67%", 1, true), "Glen: " .. block(glen, "Glen Stone"))
H.check(block(glen, "Bob Reed"):find("1 item  ·  33%", 1, true), "Bob: " .. block(glen, "Bob Reed"))
H.check(block(glen, "Ann Vale"):find("nothing yet", 1, true), "Ann: " .. block(glen, "Ann Vale"))
H.check(sees(glen, "Ranger Cloak") and sees(glen, "Trinket 1") and sees(glen, "Trinket 2"), "the items are listed")
H.check(sees(glen, "3 items  ·  started "), "summary line: how many and since when")
H.check(not sees(glen, "Nothing rolled yet"), "the empty state is gone")

H.section("3. a player with many items: the newest two and '+N more', which unfolds")
for i = 3, 6 do win(glen, "Bob", item(i)) end
H.check(order(glen) == "Bob Reed, Glen Stone, Ann Vale", "Bob leads now: " .. order(glen))
H.check(block(glen, "Bob Reed"):find("5 items  ·  71%", 1, true), "Bob: " .. block(glen, "Bob Reed"))
local more, label = moreButton(glen)
H.check(label == "+3 more", "three items are folded away: " .. tostring(label))
H.check(sees(glen, "Trinket 6") and sees(glen, "Trinket 5") and not sees(glen, "Trinket 4") and not sees(glen, "Trinket 2"), "the two newest are shown")
more.scripts.OnClick(more)
more, label = moreButton(glen)
H.check(label == "show fewer" and sees(glen, "Trinket 4") and sees(glen, "Trinket 3") and sees(glen, "Trinket 2"), "a click shows them all")
more.scripts.OnClick(more)
H.check(select(2, moreButton(glen)) == "+3 more" and not sees(glen, "Trinket 2"), "another click folds them again")

H.section("4. the group changes while it is open")
H.world.members = { "Glen", "Bob", "Ann", "Cy" }; H.groupChanged()
H.check(block(glen, "Cy Marsh"):find("nothing yet", 1, true), "a new member appears with nothing: " .. block(glen, "Cy Marsh"))
H.world.members = { "Glen", "Cy" }; H.groupChanged()
H.check(block(glen, "Ann Vale") == "", "a member who left with nothing is dropped")
H.check(block(glen, "Bob Reed"):find("left the group  ·  5 items", 1, true), "a winner who left stays, marked: " .. block(glen, "Bob Reed"))

H.section("5. hovering an item shows its tooltip")
local tipLink, tipOwner
glen.env.GameTooltip.SetHyperlink = function(_, link) tipLink = link end
glen.env.GameTooltip.SetOwner = function(_, owner) tipOwner = owner end
local row
for _, part in ipairs(parts(glen)) do
    if part.frame.link == item(6) then row = part.frame end
end
H.check(row ~= nil, "the newest item has a line")
row.scripts.OnEnter(row)
H.check(tipLink == item(6) and tipOwner == row, "the game tooltip is given the item's link")
row.scripts.OnLeave(row)

H.section("6. this run against everything on record")
local button = window(glen).viewButton
H.check(button.label:GetText() == "All time", "the button offers the long view")
button.scripts.OnClick(button)
H.check(sees(glen, "All Recorded Loot") and button.label:GetText() == "This run", "heading and button switch")
H.check(order(glen) == "Bob Reed, Dee Holt, Glen Stone", "old wins count, members without wins are left out: " .. order(glen))
H.check(block(glen, "Bob Reed"):find("6 items  ·  60%", 1, true) and block(glen, "Dee Holt"):find("2 items  ·  20%", 1, true), "shares of all wins: " .. block(glen, "Bob Reed") .. " / " .. block(glen, "Dee Holt"))
H.check(sees(glen, "10 items  ·  3 players  ·  since "), "summary line of the long view")
H.check(sees(glen, "Old Helm"), "an old win is listed")
win(glen, "Glen", item(7))
H.check(block(glen, "Glen Stone"):find("3 items", 1, true) and sees(glen, "11 items"), "the long view updates live too")
button.scripts.OnClick(button)
H.check(sees(glen, "Loot This Run") and block(glen, "Dee Holt") == "", "and back to this run")
glen.slash("history all")
H.check(window(glen):IsShown() and sees(glen, "All Recorded Loot"), "/ffa history all switches an open window to the long view")
glen.slash("history all")
H.check(not window(glen):IsShown(), "a second /ffa history all closes it")
glen.slash("history all")
H.check(window(glen):IsShown() and sees(glen, "All Recorded Loot") and block(glen, "Dee Holt") ~= "", "/ffa history all opens it in the long view")
glen.slash("history")
H.check(not window(glen):IsShown(), "/ffa history closes it whatever it shows")

H.section("7. the chat lines are still there")
glen.out = {}
glen.slash("history print 2")
H.check(H.has(glen.out, "Last 2 wins:") and H.has(glen.out, "Tally: "), "/ffa history print 2")
glen.slash("history 3")
H.check(H.has(glen.out, "Last 3 wins:"), "/ffa history 3, as before the window")
glen.slash("history print")
H.check(H.has(glen.out, "Last 11 wins:"), "/ffa history print without a number")
H.check(not window(glen):IsShown(), "printing does not open the window")
glen.slash("")
H.check(H.has(glen.out, "/ffa history %[all%]"), "the help lists the command")

H.section("8. after the run, and a new run")
H.world.members = { "Glen" }; H.groupChanged()
glen.slash("history")
H.check(sees(glen, "Loot Last Run") and window(glen).viewButton.label:GetText() == "All time", "out of a group it shows the last run")
H.check(order(glen) == "Bob Reed, Glen Stone", "its winners only, nobody marked as gone: " .. order(glen) .. " / " .. block(glen, "Bob Reed"))
H.check(not block(glen, "Bob Reed"):find("left", 1, true), "nobody is marked as having left")
H.world.members = { "Glen", "Bob", "Ann", "Cy", "Dee" }; H.groupChanged()
H.check(sees(glen, "Loot This Run") and sees(glen, "Nothing rolled yet") and #blocks(glen) == 0, "a new run starts empty, live")

H.section("9. little: five players with 30 wins fit without scrolling")
local heights, scrolls = {}, {}
window(glen).SetHeight = function(_, h) heights[#heights + 1] = h end
window(glen).scroll.SetVerticalScroll = function(_, to) scrolls[#scrolls + 1] = to end
for i = 1, 30 do win(glen, ({ "Glen", "Bob", "Ann", "Cy", "Dee" })[i % 5 + 1], item(100 + i, 2)) end
H.check(#blocks(glen) == 5 and sees(glen, "30 items  ·  started "), "five players, 30 items")
H.check(block(glen, "Ann Vale"):find("6 items  ·  20%", 1, true), "an even split: " .. block(glen, "Ann Vale"))
H.check(heights[#heights] <= 620, "the window is no taller than the wheel window: " .. tostring(heights[#heights]))
H.check(not sees(glen, "scroll for more"), "nothing to scroll")
window(glen).scripts.OnMouseWheel(window(glen), -1)
H.check(scrolls[#scrolls] == 0, "the mouse wheel has nowhere to go")

H.section("10. a long night: the list scrolls, the window stays little")
window(glen).viewButton.scripts.OnClick(window(glen).viewButton)
for i = 1, 20 do
    H.SURNAMES["Raider" .. i] = "Test"
    for k = 1, 4 do win(glen, "Raider" .. i, item(200 + i * 10 + k, 4)) end
end
H.check(#blocks(glen) == 25, "25 players on record: " .. #blocks(glen))
H.check(heights[#heights] == 620, "the window stops growing at 620: " .. tostring(heights[#heights]))
H.check(sees(glen, "scroll for more"), "it says there is more")
window(glen).scripts.OnMouseWheel(window(glen), -1)
H.check(scrolls[#scrolls] == 48, "one notch down moves the list: " .. tostring(scrolls[#scrolls]))
for _ = 1, 200 do window(glen).scripts.OnMouseWheel(window(glen), -1) end
local bottom = scrolls[#scrolls]
window(glen).scripts.OnMouseWheel(window(glen), -1)
H.check(bottom > 48 and scrolls[#scrolls] == bottom, "it stops at the end of the list: " .. tostring(bottom))
for _ = 1, 200 do window(glen).scripts.OnMouseWheel(window(glen), 1) end
H.check(scrolls[#scrolls] == 0, "and at its top")

H.section("11. /ffa clear empties the open window")
glen.slash("clear")
H.check(sees(glen, "No wins recorded yet") and #blocks(glen) == 0, "the long view says nothing is recorded")
H.check(heights[#heights] < 300 and not sees(glen, "scroll for more"), "and shrinks back: " .. tostring(heights[#heights]))
window(glen).viewButton.scripts.OnClick(window(glen).viewButton)
H.check(sees(glen, "Nothing rolled yet") and sees(glen, "The first drop of this run will show up here."), "this run is empty too, with nothing earlier to point at")

H.section("12. the counting on its own")
local players, total = glen.ns.History.Tally({
    { winner = "A-X", link = "a" }, { winner = "B-X", link = "b" }, { winner = "B-X", link = "c" }, { link = "broken" },
}, { "C-X", "A-X" })
H.check(total == 3 and #players == 3, "three wins, three players; a record without a winner is skipped")
H.check(players[1].name == "B-X" and players[1].wins == 2 and players[1].items[1].link == "c", "most wins first, newest item first")
H.check(players[2].name == "A-X" and players[3].name == "C-X" and players[3].wins == 0, "then by name, members without wins last")

H.finish()
