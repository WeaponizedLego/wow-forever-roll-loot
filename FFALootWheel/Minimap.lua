-- FFA Loot Wheel: the minimap button. A tiny wheel on the minimap's edge that shows at a
-- glance whether the addon is rolling, waiting or switched off, and switches it on or
-- off with a click, even inside a Free For All group.
--
-- No library and no image files: the button is drawn from the same discs and lines as
-- the big wheel. It is a child of the minimap itself, so it moves and fades with it
-- when another addon slides the minimap around.
local ADDON, ns = ...

local UI = ns.UI
local C = UI.C
local Mix, Disc = UI.Mix, UI.Disc

local Button = {}
ns.MinimapButton = Button

local unpack = unpack or table.unpack
local atan2 = math.atan2 or math.atan -- Lua 5.4 dropped atan2; its atan takes both numbers

local TWO_PI = math.pi * 2
local SIZE = 31             -- the clickable square, the size other minimap buttons use
local RIM = 27              -- diameter of the gold rim
local FACE = 11             -- radius of the dark face, and the length of a spoke
local SPOKES = 6
local OUTSIDE = 5           -- how far beyond the minimap's edge the button's centre sits
local DEFAULT_ANGLE = 210   -- degrees, 0 is to the right, counted anticlockwise
local TURN = TWO_PI / 12    -- while rolling the little wheel turns once in 12 seconds

-- Which quarters of the minimap are round, for every shape an interface addon can
-- report through GetMinimapShape. Quarters: 1 bottom right, 2 bottom left, 3 top right,
-- 4 top left. The game's own minimap is round and has no such function.
local SHAPES = {
    ["ROUND"] = { true, true, true, true },
    ["SQUARE"] = { false, false, false, false },
    ["CORNER-TOPLEFT"] = { false, false, false, true },
    ["CORNER-TOPRIGHT"] = { false, false, true, false },
    ["CORNER-BOTTOMLEFT"] = { false, true, false, false },
    ["CORNER-BOTTOMRIGHT"] = { true, false, false, false },
    ["SIDE-LEFT"] = { false, true, false, true },
    ["SIDE-RIGHT"] = { true, false, true, false },
    ["SIDE-TOP"] = { false, false, true, true },
    ["SIDE-BOTTOM"] = { true, true, false, false },
    ["TRICORNER-TOPLEFT"] = { false, true, true, true },
    ["TRICORNER-TOPRIGHT"] = { true, false, true, true },
    ["TRICORNER-BOTTOMLEFT"] = { true, true, false, true },
    ["TRICORNER-BOTTOMRIGHT"] = { true, true, true, false },
}

-- What the wheel looks like in each state. Rolling is the full gold wheel with a green
-- lamp in its hub (and it turns); waiting is the same wheel in dull gold, standing
-- still; switched off is grey, with a red stroke through it added on top.
local DARK_GREY = { Mix(C.grey, C.outline, 0.45) }
local LOOKS = {
    active = { rim = C.gold, face = C.face, spoke = C.gold, ring = C.border, lamp = C.good },
    idle = { rim = C.border, face = C.face, spoke = C.border, ring = C.rule, lamp = C.label },
    off = { rim = DARK_GREY, face = C.gap, spoke = DARK_GREY, ring = DARK_GREY, lamp = C.gap },
}

local button, settings
local rim, face, ring, lamp
local spokes, stroke = {}, {}
local turn = 0
local dragging, dragEnded, hovered = false, -1, false

-- "active": rolling in a Free For All group. "idle": switched on, but no such group.
-- "off": switched off by the player.
function Button.State()
    if not ns.IsEnabled() then return "off" end
    return ns.active and "active" or "idle"
end

----------------------------------------------------------------------
-- Place on the minimap's edge
----------------------------------------------------------------------
local function Place()
    if not button then return end
    local angle = math.rad(settings.angle)
    local x, y = math.cos(angle), math.sin(angle)
    local quarter = 1
    if x < 0 then quarter = quarter + 1 end
    if y > 0 then quarter = quarter + 2 end
    local shape = GetMinimapShape and GetMinimapShape() or "ROUND"
    local round = (SHAPES[shape] or SHAPES.ROUND)[quarter]
    local w = (Minimap:GetWidth() or 0) / 2 + OUTSIDE
    local h = (Minimap:GetHeight() or 0) / 2 + OUTSIDE
    if round then
        x, y = x * w, y * h
    else
        -- A straight edge: head for the corner and stop at the edge, so the button
        -- runs along the side and takes the corner a little short.
        x = math.max(-w, math.min(x * (math.sqrt(2) * w - 10), w))
        y = math.max(-h, math.min(y * (math.sqrt(2) * h - 10), h))
    end
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", x, y)
end
Button.Place = Place

----------------------------------------------------------------------
-- Drawing
----------------------------------------------------------------------
local function DrawSpokes()
    for i = 1, SPOKES do
        local a = turn + (i - 1) * TWO_PI / SPOKES
        spokes[i]:SetEndPoint("CENTER", button, math.cos(a) * FACE, math.sin(a) * FACE)
    end
end

-- The mouse position, turned into an angle around the minimap's centre.
local function FollowCursor()
    local mx, my = Minimap:GetCenter()
    local px, py = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    if not (mx and my and px and py and scale and scale > 0) then return end
    settings.angle = math.deg(atan2(py / scale - my, px / scale - mx)) % 360
    Place()
end

local function OnUpdate(_, elapsed)
    if dragging then FollowCursor() end
    if button.state == "active" then
        turn = (turn + elapsed * TURN) % TWO_PI
        DrawSpokes()
    end
end

-- The button only works every frame while it has something to move.
local function SetUpdater()
    button:SetScript("OnUpdate", (dragging or button.state == "active") and OnUpdate or nil)
end

local function Paint()
    if not button then return end
    local state = Button.State()
    local look = LOOKS[state]
    button.state = state
    if hovered then
        rim:SetColorTexture(Mix(look.rim, C.bright, 0.5))
    else
        rim:SetColorTexture(unpack(look.rim))
    end
    face:SetColorTexture(unpack(look.face))
    ring:SetColorTexture(unpack(look.ring))
    lamp:SetColorTexture(unpack(look.lamp))
    for i = 1, SPOKES do
        spokes[i]:SetColorTexture(look.spoke[1], look.spoke[2], look.spoke[3], 0.85)
    end
    for i = 1, #stroke do stroke[i]:SetShown(state == "off") end
    SetUpdater()
end

----------------------------------------------------------------------
-- Tooltip
----------------------------------------------------------------------
local function Hint(key, what)
    return UI.ColorCode(unpack(C.gold)) .. key .. "|r  " .. what
end

-- The tooltip as a list of { text, colour }: the name, the state in words, the clicks.
function Button.TooltipLines()
    local state = Button.State()
    local lines = { { "FFA Loot Wheel", C.gold } }
    if state == "active" then
        lines[#lines + 1] = { "Active - this group's loot is rolled on the wheel.", C.good }
        if ns.IsLeader() then
            lines[#lines + 1] = { "You lead the group, so you own the rolls.", C.soft }
        else
            local leader = ns.LeaderName()
            lines[#lines + 1] = { "Roll owner: " .. (leader and UI.PlayerText(leader) or "unknown") .. ".", C.soft }
        end
    elseif state == "idle" then
        lines[#lines + 1] = { "Idle - " .. (IsInGroup() and "this group's loot is not Free For All." or "you are not in a group."), C.label }
        lines[#lines + 1] = { "It starts by itself in a Free For All group.", C.soft }
    else
        lines[#lines + 1] = { "Switched off - nothing is rolled or shown.", C.bad }
        lines[#lines + 1] = { "It stays off, even in a Free For All group.", C.soft }
    end
    local even = ns.RollMode() == "even"
    lines[#lines + 1] = { "Roll mode: " .. (even and "even shares - fewest items gets the next" or "wheel - random") ..
        ((IsInGroup() and not ns.IsLeader()) and " (yours, used while you lead)" or ""), C.soft }
    lines[#lines + 1] = { " ", C.ivory }
    lines[#lines + 1] = { Hint("Left-click", state == "off" and "switch it on" or "switch it off"), C.ivory }
    lines[#lines + 1] = { Hint("Right-click", "who won what"), C.ivory }
    lines[#lines + 1] = { Hint("Shift-click", "items to hand over"), C.ivory }
    lines[#lines + 1] = { Hint("Ctrl-click", even and "roll on the wheel instead" or "share items out evenly instead"), C.ivory }
    lines[#lines + 1] = { Hint("Drag", "move this button"), C.ivory }
    return lines
end

-- The tooltip opens away from the screen's edge, wherever the minimap has been put.
local function TooltipAnchor()
    local x, y = button:GetCenter()
    local scale, screen = button:GetEffectiveScale(), UIParent:GetEffectiveScale()
    local width, height = UIParent:GetWidth(), UIParent:GetHeight()
    if not (x and y and scale and screen and width and height) then return "TOPRIGHT", button, "BOTTOMLEFT" end
    x, y = x * scale / screen, y * scale / screen
    local right, top = x > width / 2, y > height / 2
    return (top and "TOP" or "BOTTOM") .. (right and "RIGHT" or "LEFT"), button,
        (top and "BOTTOM" or "TOP") .. (right and "LEFT" or "RIGHT")
end

local function ShowTooltip()
    GameTooltip:SetOwner(button, "ANCHOR_NONE")
    GameTooltip:ClearAllPoints()
    GameTooltip:SetPoint(TooltipAnchor())
    for _, line in ipairs(Button.TooltipLines()) do
        GameTooltip:AddLine(line[1], line[2][1], line[2][2], line[2][3])
    end
    GameTooltip:Show()
end

----------------------------------------------------------------------
-- Mouse
----------------------------------------------------------------------
-- The history and trade windows belong to other parts; their commands open them.
local function Open(command)
    local run = SlashCmdList and SlashCmdList["FFALOOTWHEEL"]
    if run then run(command) end
end

local function OnClick(_, mouseButton)
    -- Letting go after a drag is not a click. The game should not report one, but a
    -- drag that also switched the addon off would be a nasty surprise.
    if dragging or GetTime() - dragEnded < 0.2 then return end
    if IsShiftKeyDown and IsShiftKeyDown() then
        Open("trade")
    elseif IsControlKeyDown and IsControlKeyDown() then
        Open("mode toggle")
    elseif mouseButton == "RightButton" then
        Open("history")
    else
        ns.SetEnabled(not ns.IsEnabled())
    end
end

local function OnDragStart()
    dragging = true
    GameTooltip:Hide()
    SetUpdater()
end

local function OnDragStop()
    if not dragging then return end
    dragging, dragEnded = false, GetTime()
    SetUpdater()
    if hovered then ShowTooltip() end
end

local function CreateButton()
    local b = CreateFrame("Button", "FFALootWheelMinimapButton", Minimap)
    b:SetSize(SIZE, SIZE)
    -- Above the map and the things the game draws on it, like every minimap button.
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    if b.SetFixedFrameStrata then b:SetFixedFrameStrata(true) end
    if b.SetFixedFrameLevel then b:SetFixedFrameLevel(true) end
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")

    -- From the outside in: a dark edge to stand out from the map, the rim, the face.
    Disc(b, "BACKGROUND", -8, RIM + 2, C.outline)
    rim = Disc(b, "BACKGROUND", -7, RIM, C.gold)
    face = Disc(b, "ARTWORK", -1, FACE * 2, C.face)
    for i = 1, SPOKES do
        spokes[i] = b:CreateLine(nil, "ARTWORK", nil, 3)
        spokes[i]:SetThickness(1)
        spokes[i]:SetStartPoint("CENTER", b, 0, 0)
    end
    ring = Disc(b, "OVERLAY", 4, 9, C.border)
    lamp = Disc(b, "OVERLAY", 5, 5, C.good)

    -- Switched off: a red stroke through the wheel, on a dark one so it reads on any map.
    for i, part in ipairs({ { 5, C.outline }, { 2.5, C.bad } }) do
        local line = b:CreateLine(nil, "OVERLAY", nil, 5 + i)
        line:SetThickness(part[1])
        line:SetColorTexture(unpack(part[2]))
        line:SetStartPoint("CENTER", b, -9, 9)
        line:SetEndPoint("CENTER", b, 9, -9)
        stroke[i] = line
    end
    b.spokes, b.stroke = spokes, stroke

    b:SetScript("OnClick", OnClick)
    b:SetScript("OnDragStart", OnDragStart)
    b:SetScript("OnDragStop", OnDragStop)
    b:SetScript("OnEnter", function()
        hovered = true
        Paint()
        if not dragging then ShowTooltip() end
    end)
    b:SetScript("OnLeave", function()
        hovered = false
        Paint()
        GameTooltip:Hide()
    end)
    -- A button hidden in the middle of a drag never hears the mouse being let go.
    b:SetScript("OnHide", function()
        dragging, hovered = false, false
        Paint()
    end)
    -- An addon that hides the minimap's children and shows them all again must not
    -- bring back a button the player has hidden.
    b:SetScript("OnShow", function(self)
        if settings.hide then self:Hide() end
    end)
    return b
end

----------------------------------------------------------------------
-- Start
----------------------------------------------------------------------
ns.On("PLAYER_LOGIN", function()
    if button or not Minimap or not ns.db then return end
    local db = ns.db
    if type(db.minimap) ~= "table" then db.minimap = {} end
    settings = db.minimap
    if type(settings.angle) ~= "number" then settings.angle = DEFAULT_ANGLE end
    settings.hide = settings.hide and true or false

    button = CreateButton()
    Button.frame = button
    DrawSpokes()
    Paint()
    Place()
    button:SetShown(not settings.hide)

    -- An interface addon may make the minimap square or resize it after we are placed.
    if Minimap.HookScript then Minimap:HookScript("OnSizeChanged", Place) end
    C_Timer.After(2, Place)
end)

ns.On("PLAYER_ENTERING_WORLD", Place)

ns.Listen("STATE", function()
    Paint()
    if button and hovered and not dragging then ShowTooltip() end
end)

-- The leader can change without the state changing; keep an open tooltip right.
ns.Listen("ROSTER", function()
    if button and hovered and not dragging then ShowTooltip() end
end)

-- A Ctrl-click changes the roll mode under the mouse: show the new one.
ns.Listen("ROLL_MODE", function()
    if button and hovered and not dragging then ShowTooltip() end
end)

ns.Command("minimap", function(rest)
    if not button then return end
    rest = (rest or ""):lower()
    if rest == "show" then
        settings.hide = false
    elseif rest == "hide" then
        settings.hide = true
    else
        settings.hide = not settings.hide
    end
    button:SetShown(not settings.hide)
    Place()
    ns.Print(settings.hide and "Minimap button hidden. /ffa minimap shows it again."
        or "Minimap button shown. Left-click it to switch the addon on or off.")
end, "/ffa minimap - hide or show the minimap button")
