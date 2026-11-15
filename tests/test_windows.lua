-- Windows stay where the player dragged them, also after a reload.
local H = dofile("tests/harness.lua")

-- Bob stands for Glen's next login: he starts with the settings Glen saved.
local saved
H.extend(function(client, env)
    if client.name == "Bob" then env.FFALootWheelDB = saved end
end)

local glen = H.newClient("Glen")
H.login()

-- Let go of a window after dragging it so that its top left corner is at (left, top).
local function dragTo(frame, left, top)
    rawset(frame, "GetLeft", function() return left end)
    rawset(frame, "GetTop", function() return top end)
    frame.scripts.OnDragStop(frame)
end

local function at(frame, env, left, top)
    local p = frame.point
    return p and p[1] == "TOPLEFT" and p[2] == env.UIParent and p[3] == "BOTTOMLEFT" and p[4] == left and p[5] == top
end

H.section("1. a window starts out where it always did")
glen.slash("test"); H.pump(1)
local wheel = glen.env.FFALootWheelFrame
H.check(wheel.point[1] == "CENTER" and wheel.point[4] == 0 and wheel.point[5] == 40, "the wheel opens in the middle the first time")
H.check(glen.env.FFALootWheelDB.windows == nil or next(glen.env.FFALootWheelDB.windows) == nil, "nothing saved before it is moved")

H.section("2. dragging it saves the spot")
dragTo(wheel, 120, 900)
H.check(at(wheel, glen.env, 120, 900), "hung from its top left corner where it was dropped")
local spot = glen.env.FFALootWheelDB.windows.FFALootWheelFrame
H.check(spot and spot.left == 120 and spot.top == 900, "the spot is in the saved settings")
H.pump(12) -- the demo spin ends and the window closes
glen.slash("test"); H.pump(1)
H.check(wheel:IsShown() and at(wheel, glen.env, 120, 900), "the next spin opens it in the same place")

H.section("3. the history and hand-over windows remember their own spots")
glen.slash("history"); glen.slash("trade")
local history, trade = glen.env.FFALootWheelHistoryFrame, glen.env.FFALootWheelTradeFrame
H.check(history.point[1] == "TOPLEFT" and history.point[3] == "CENTER", "history starts beside the wheel")
dragTo(history, 1400, 800); dragTo(trade, 30, 500)
H.check(at(history, glen.env, 1400, 800) and at(trade, glen.env, 30, 500), "each is where it was dropped")
H.check(at(wheel, glen.env, 120, 900), "moving them does not move the wheel")

H.section("4. after a reload every window comes back where it was left")
saved = glen.env.FFALootWheelDB
H.clients.Glen = nil
H.world.members = { "Bob", "Ann" }; H.world.leader = "Bob"
local bob = H.newClient("Bob")
H.login()
bob.slash("test"); bob.slash("history"); bob.slash("trade"); H.pump(1)
H.check(at(bob.env.FFALootWheelFrame, bob.env, 120, 900), "the wheel")
H.check(at(bob.env.FFALootWheelHistoryFrame, bob.env, 1400, 800), "the history window")
H.check(at(bob.env.FFALootWheelTradeFrame, bob.env, 30, 500), "the hand-over window")

H.section("5. /ffa resetpos puts them back where they started")
bob.slash("resetpos")
local w, h = bob.env.FFALootWheelFrame, bob.env.FFALootWheelHistoryFrame
H.check(w.point[1] == "CENTER" and w.point[5] == 40, "the wheel is in the middle again")
H.check(h.point[1] == "TOPLEFT" and h.point[3] == "CENTER", "history is beside it again")
H.check(next(bob.env.FFALootWheelDB.windows) == nil and H.has(bob.out, "back where they started"), "nothing is saved any more, and it says so")

H.section("6. a saved spot that is not usable is ignored")
bob.env.FFALootWheelDB.windows = { FFALootWheelFrame = { left = "far", top = 3 }, FFALootWheelHistoryFrame = "nonsense" }
bob.slash("resetpos"); bob.env.FFALootWheelDB.windows = { FFALootWheelFrame = { left = "far", top = 3 } }
bob.ns.UI.PlaceWindow(w)
H.check(w.point[1] == "CENTER", "falls back to the starting place")

H.finish()
