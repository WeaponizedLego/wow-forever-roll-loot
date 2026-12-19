-- Even shares: the roll mode where whoever has won the fewest items this session gets the
-- next one, shown as a pie of the split that morphs when the win is added.
-- Party: Glen (leader, addon), Bob (addon), Ann (no addon).
local H = dofile("tests/harness.lua")

local glen, bob = H.newClient("Glen"), H.newClient("Bob")
H.login()

local n = 0
local function drop() -- Ann picks up a new green; returns its link
    n = n + 1
    local link = H.link(9600 + n, "Even Thing " .. n, 2)
    H.pickup("Ann", link)
    return link
end
local function history(client) return client.env.FFALootWheelDB.history end
local function tally(client)
    local t = {}
    for _, e in ipairs(client.ns.SessionHistory()) do t[e.winner] = (t[e.winner] or 0) + 1 end
    return t
end
local function lastChat() return H.world.chat[#H.world.chat] and H.world.chat[#H.world.chat].text or "" end

-- Where the winner's label sits on a client's wheel, from the pointer at the top.
local function winnerLabel(client)
    local winner = history(client)[#history(client)].winner:match("^[^-]+")
    local found
    local function walk(w)
        if w.kind == "FontString" and w.shown and type(w.text) == "string" and w.text:match("^" .. winner .. "  %d+$") and w.point then found = w end
        for _, c in ipairs(w.children) do walk(c) end
    end
    for _, f in ipairs(client.frames) do walk(f) end
    if not found then return nil end
    local x, y = found.point[4], found.point[5]
    return math.atan(y, x) - math.pi / 2, x, y, found.text
end

H.section("1. the mode is the random wheel until the leader picks even shares")
glen.slash("mode")
H.check(glen.ns.RollMode() == "wheel" and H.has(glen.out, "Roll mode: Wheel"), "starts as the wheel, and /ffa mode says so")
glen.slash("mode even")
H.check(glen.ns.RollMode() == "even" and glen.env.FFALootWheelDB.rollMode == "even", "/ffa mode even switches and saves it")
bob.slash("mode even")
H.check(H.has(bob.out, "leader's own mode decides"), "a member is told the leader's mode decides")
bob.slash("mode wheel")
glen.slash("status")
H.check(H.has(glen.out, "Your roll mode: Even"), "/ffa status shows the mode")

H.section("2. three drops in a row: one each, even while the earlier ones are still showing")
drop(); drop(); drop()
H.pump(26)
local t = tally(glen)
H.check(#history(glen) == 3 and t["Glen-Stone"] == 1 and t["Bob-Reed"] == 1 and t["Ann-Vale"] == 1,
    "Glen, Bob and Ann won one each (" .. tostring(t["Glen-Stone"]) .. "/" .. tostring(t["Bob-Reed"]) .. "/" .. tostring(t["Ann-Vale"]) .. ")")
H.check(#history(bob) == 3 and history(bob)[3].winner == history(glen)[3].winner, "Bob's client recorded the same wins")
H.check(lastChat():find("wins .*%(even shares%)"), "the announcement says it was even shares: " .. lastChat())

H.section("3. three more: everyone has two")
drop(); drop(); drop(); H.pump(26)
t = tally(glen)
H.check(t["Glen-Stone"] == 2 and t["Bob-Reed"] == 2 and t["Ann-Vale"] == 2, "two each")

H.section("4. the pie: both wheels show the counts and stop with the winner under the pointer")
local before = tally(glen)
drop(); H.pump(6) -- 5 seconds of pie, then the result is held
local winner = history(glen)[#history(glen)].winner
local go, gx, gy, text = winnerLabel(glen)
local bo, bx, by = winnerLabel(bob)
H.check(text == winner:match("^[^-]+") .. "  " .. (before[winner] + 1), "the winner's label shows their new count: " .. tostring(text))
H.check(go and bo and math.abs(go) < 0.01 and math.abs(bo) < 0.01, string.format("winner's slice centred under the pointer (%.3f rad off)", go or -1))
H.check(gx and bx and math.abs(gx - bx) < 1e-6 and math.abs(gy - by) < 1e-6, "both pies stopped at the identical position")
H.check(glen.env.FFALootWheelFrame.statusLabel:GetText() == "Winner", "the result is shown")
H.pump(3)

H.section("5. someone who joins late gets items until they have caught up")
H.world.members = { "Glen", "Bob", "Ann", "Cy" }
H.groupChanged()
drop(); drop(); H.pump(16)
t = tally(glen)
H.check(t["Cy-Marsh"] == 2, "Cy won the next two (" .. tostring(t["Cy-Marsh"]) .. ")")
H.world.members = { "Glen", "Bob", "Ann" }; H.groupChanged()

H.section("6. a member on an older version sees a normal spin to the same winner")
local newer = bob.ns.comm.E
bob.ns.comm.E = nil
drop(); H.pump(1)
H.check(bob.env.FFALootWheelFrame.statusLabel:GetText() == "Spinning" and glen.env.FFALootWheelFrame.statusLabel:GetText() == "Even shares", "Bob sees a spinning wheel, Glen the pie")
H.pump(8)
H.check(#history(bob) == #history(glen) and history(bob)[#history(bob)].winner == history(glen)[#history(glen)].winner, "same winner recorded")
bob.ns.comm.E = newer

H.section("7. back to the wheel: no more even shares")
glen.slash("mode toggle")
H.check(glen.ns.RollMode() == "wheel", "/ffa mode toggle switches back")
drop(); H.pump(10)
H.check(not lastChat():find("even shares"), "a plain wheel win: " .. lastChat())

H.section("8. the demo spin follows the mode and is not recorded")
glen.slash("mode even")
local wins = #history(glen)
glen.slash("test"); H.pump(8)
H.check(H.has(glen.out, "Demo: ") and #history(glen) == wins, "demo pie played, nothing recorded")

H.section("9. the minimap tooltip shows the mode")
local function tip(client)
    local parts = {}
    for _, line in ipairs(client.ns.MinimapButton.TooltipLines()) do parts[#parts + 1] = line[1] end
    return table.concat(parts, "\n")
end
H.check(tip(glen):find("Roll mode: even shares") and tip(glen):find("Ctrl%-click"), "even shares and the Ctrl-click hint are listed")
H.check(tip(bob):find("Roll mode: wheel.*used while you lead"), "a member sees their own mode, marked as used while they lead")

H.finish()
