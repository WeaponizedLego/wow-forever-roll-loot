-- FFA Loot Wheel: the shared look. Colours, fonts and the small building blocks every
-- window of the addon is made from, so they all match.
--
-- Nothing here uses image files: panels and rules are solid colours, circles are a solid
-- colour behind a round mask, diamonds are squares turned 45 degrees.
local ADDON, ns = ...

local UI = {}
ns.UI = UI

local unpack = unpack or table.unpack

local FONT_DIR = "Interface\\AddOns\\FFALootWheel\\Fonts\\"
UI.FONT_TITLE = FONT_DIR .. "Marcellus-Regular.ttf"            -- names, items, headings
UI.FONT_CAPS = FONT_DIR .. "MarcellusSC-Regular.ttf"           -- small-capital labels
UI.FONT_SMALL = FONT_DIR .. "BarlowSemiCondensed-SemiBold.ttf" -- detail lines and numbers

-- "1f1b17" -> { r, g, b } in 0..1
function UI.Hex(hex)
    return { tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255 }
end
local Hex = UI.Hex

-- The palette. Every colour is a { r, g, b } table.
UI.C = {
    panel = Hex("1f1b17"), outline = Hex("0a0908"), hairline = Hex("3d3327"),
    border = Hex("8a7030"), gold = Hex("dcc277"), label = Hex("c4a552"), rule = Hex("5f4d22"),
    ivory = Hex("e6dfcf"), bright = Hex("f4ecd6"), muted = Hex("a89f8d"), soft = Hex("c9c0ae"),
    face = Hex("231e19"), gap = Hex("0f0d0b"), hub = Hex("19171b"), row = Hex("2a241d"),
    ember = Hex("d8692a"), emberEdge = Hex("f0c8a0"), grey = Hex("8a8378"),
    good = Hex("7fc66a"), bad = Hex("d9624f"),
}
local C = UI.C

-- Players whose class is unknown (the demo's stand-ins, people who left) still get a colour each.
local SPARE = { Hex("3fc7eb"), Hex("f48cba"), Hex("ffffff"), Hex("2f86e0"), Hex("aad372"), Hex("ff7c0a"), Hex("8788ee"), Hex("fff468"), Hex("c69b6d") }
local QUALITY = { [0] = Hex("9d9d9d"), Hex("ffffff"), Hex("1eff00"), Hex("0070dd"), Hex("a335ee"), Hex("ff8000") }

-- A colour between `a` and `b`; share 0 is a, 1 is b. Returns r, g, b.
function UI.Mix(a, b, share)
    return a[1] + (b[1] - a[1]) * share, a[2] + (b[2] - a[2]) * share, a[3] + (b[3] - a[3]) * share
end

-- A colour for text on the dark panel: dark class colours (shaman blue) are lifted. Returns r, g, b.
function UI.Readable(color)
    local light = 0.2126 * color[1] + 0.7152 * color[2] + 0.0722 * color[3]
    if light >= 0.3 then return color[1], color[2], color[3] end
    return UI.Mix(color, { 1, 1, 1 }, 0.35)
end

-- "|cffrrggbb" for use inside a text.
function UI.ColorCode(r, g, b)
    return string.format("|cff%02x%02x%02x", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end

-- A player's class colour as { r, g, b }. `full` is a roster name ("Name-Second").
-- Someone whose class is not known gets a spare colour picked by `index` (or by their name).
function UI.ClassColor(full, index)
    local info = full and ns.roster.info[full]
    local color = info and info.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[info.class]
    if color then return { color.r, color.g, color.b } end
    if not index then
        index = 0
        for i = 1, #(full or "") do index = index + full:byte(i) end
    end
    return SPARE[(index - 1) % #SPARE + 1]
end

-- A player's name for display, in their class colour made readable.
function UI.PlayerText(full)
    return UI.ColorCode(UI.Readable(UI.ClassColor(full))) .. ns.Short(full) .. "|r"
end

-- An item link's quality colour as { r, g, b }, and the quality number (may be nil).
function UI.QualityColor(link)
    local quality = ns.LinkQuality and ns.LinkQuality(link)
    local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    if color then return { color.r, color.g, color.b }, quality end
    return QUALITY[quality or 1] or QUALITY[1], quality
end

-- The item's name in its quality colour, without the brackets of a chat link.
function UI.ItemText(link)
    local name = link:match("%[(.-)%]") or link
    return UI.ColorCode(unpack((UI.QualityColor(link)))) .. name .. "|r"
end

-- The icon for an item link (a question mark when the game does not know it yet).
function UI.ItemIcon(link)
    local icon
    if C_Item and C_Item.GetItemIconByID then
        local ok, result = pcall(C_Item.GetItemIconByID, link)
        if ok then icon = result end
    end
    if not icon and GetItemIcon then
        local ok, result = pcall(GetItemIcon, link)
        if ok then icon = result end
    end
    return icon or "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- The game's tooltip for an item link, with a line saying what a right-click does
-- (put the item on the blacklist or take it off). Hides the tooltip when there is no link.
function UI.ItemTooltip(owner, link)
    if not link or not link:find("|H", 1, true) then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    if not pcall(GameTooltip.SetHyperlink, GameTooltip, link) then
        GameTooltip:Hide()
        return
    end
    if ns.IsBlacklisted(link) then
        GameTooltip:AddLine("Blacklisted - right-click to roll it again", C.bad[1], C.bad[2], C.bad[3])
    else
        GameTooltip:AddLine("Right-click: never roll this item again", C.muted[1], C.muted[2], C.muted[3])
    end
    GameTooltip:Show()
end

-- Cut a long text without splitting a UTF-8 character.
function UI.Truncate(text, maxChars)
    local out, n = {}, 0
    for char in text:gmatch("[\1-\127\194-\244][\128-\191]*") do
        n = n + 1
        if n > maxChars then break end
        out[n] = char
    end
    return table.concat(out)
end

-- Use one of the addon's fonts, or the game's own if the file cannot be loaded.
function UI.SetFont(fontString, file, size)
    fontString:SetFont(file, size, "")
    if not fontString:GetFont() then fontString:SetFont(STANDARD_TEXT_FONT, size, "") end
end

-- A one-line text. `file` is one of UI.FONT_*, `color` a { r, g, b }.
function UI.Text(parent, file, size, color)
    local fontString = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    UI.SetFont(fontString, file, size)
    fontString:SetTextColor(unpack(color or C.ivory))
    fontString:SetWordWrap(false)
    return fontString
end

-- A solid-colour texture. Size and place it yourself.
function UI.Solid(parent, layer, sublevel, color, alpha)
    local tex = parent:CreateTexture(nil, layer, nil, sublevel or 0)
    tex:SetColorTexture(color[1], color[2], color[3], alpha or 1)
    return tex
end

-- A one-unit frame line around `parent`, `inset` units inside its edge (negative: outside).
function UI.Outline(parent, layer, inset, color)
    local top, bottom = UI.Solid(parent, layer, 0, color), UI.Solid(parent, layer, 0, color)
    local left, right = UI.Solid(parent, layer, 0, color), UI.Solid(parent, layer, 0, color)
    top:SetPoint("TOPLEFT", inset, -inset)
    top:SetPoint("TOPRIGHT", -inset, -inset)
    top:SetHeight(1)
    bottom:SetPoint("BOTTOMLEFT", inset, inset)
    bottom:SetPoint("BOTTOMRIGHT", -inset, inset)
    bottom:SetHeight(1)
    left:SetPoint("TOPLEFT", inset, -inset)
    left:SetPoint("BOTTOMLEFT", inset, inset)
    left:SetWidth(1)
    right:SetPoint("TOPRIGHT", -inset, -inset)
    right:SetPoint("BOTTOMRIGHT", -inset, inset)
    right:SetWidth(1)
end

-- A square standing on its corner. Place it yourself.
function UI.Diamond(parent, layer, sublevel, size, color)
    local tex = UI.Solid(parent, layer, sublevel, color)
    tex:SetSize(size, size)
    tex:SetRotation(math.pi / 4)
    return tex
end

-- A filled circle, centred on `parent`: a solid colour behind a round mask.
function UI.Disc(parent, layer, sublevel, diameter, color)
    local tex = UI.Solid(parent, layer, sublevel, color)
    tex:SetSize(diameter, diameter)
    tex:SetPoint("CENTER")
    if parent.CreateMaskTexture then
        local mask = parent:CreateMaskTexture()
        mask:SetAllPoints(tex)
        local ok = pcall(mask.SetTexture, mask, "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask",
            "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        if ok then tex:AddMaskTexture(mask) end
    end
    return tex
end

-- A horizontal hairline across `parent`, `y` units below its top (negative y) or above
-- its bottom (use anchor "BOTTOM"), with `margin` units free at each end.
function UI.Rule(parent, anchor, y, margin, color)
    local rule = UI.Solid(parent, "ARTWORK", 0, color or C.hairline)
    rule:SetHeight(1)
    rule:SetPoint(anchor .. "LEFT", margin, y)
    rule:SetPoint(anchor .. "RIGHT", -margin, y)
    return rule
end

-- The panel every window stands on: warm dark ground, a gold line, a hairline inside it
-- and a gold stud on each corner.
function UI.Panel(f)
    UI.Solid(f, "BACKGROUND", 0, C.panel, 0.97):SetAllPoints()
    UI.Outline(f, "BORDER", -1, C.outline)
    UI.Outline(f, "BORDER", 0, C.border)
    UI.Outline(f, "BORDER", 4, C.hairline)
    for _, corner in ipairs({ "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }) do
        UI.Diamond(f, "OVERLAY", 2, 7, C.gold):SetPoint("CENTER", f, corner, 0, 0)
    end
end

-- The cross in a window's top right corner. Returns the button.
function UI.CloseButton(f)
    local close = CreateFrame("Button", nil, f)
    close:SetSize(28, 28)
    close:SetPoint("TOPRIGHT", -8, -8)
    local strokes = {}
    for i, ends in ipairs({ { -5, 5, 5, -5 }, { -5, -5, 5, 5 } }) do
        local stroke = close:CreateLine(nil, "OVERLAY")
        stroke:SetThickness(1.6)
        stroke:SetColorTexture(unpack(C.muted))
        stroke:SetStartPoint("CENTER", close, ends[1], ends[2])
        stroke:SetEndPoint("CENTER", close, ends[3], ends[4])
        strokes[i] = stroke
    end
    close:SetScript("OnEnter", function() for _, s in ipairs(strokes) do s:SetColorTexture(unpack(C.bright)) end end)
    close:SetScript("OnLeave", function() for _, s in ipairs(strokes) do s:SetColorTexture(unpack(C.muted)) end end)
    close:SetScript("OnClick", function() f:Hide() end)
    return close
end

-- A window's heading: its title in small capitals over a rule with a small diamond.
-- Takes up the top 50 units of the window. Returns the title text.
function UI.Header(f, title)
    local header = UI.Text(f, UI.FONT_CAPS, 13, C.label)
    header:SetPoint("TOP", 0, -19)
    header:SetText(title)
    local left, right = UI.Solid(f, "ARTWORK", 0, C.rule), UI.Solid(f, "ARTWORK", 0, C.rule)
    left:SetHeight(1)
    left:SetPoint("LEFT", f, "TOPLEFT", 22, -49)
    left:SetPoint("RIGHT", f, "TOP", -11, -49)
    right:SetHeight(1)
    right:SetPoint("LEFT", f, "TOP", 11, -49)
    right:SetPoint("RIGHT", f, "TOPRIGHT", -22, -49)
    UI.Diamond(f, "ARTWORK", 0, 6, C.label):SetPoint("CENTER", f, "TOP", 0, -49)
    return header
end

----------------------------------------------------------------------
-- Where windows stand
----------------------------------------------------------------------
-- A window the player has dragged stays where they left it, also after a reload or a
-- new login. The spot is kept per window name in the saved settings as the place of
-- its top left corner, so a window that grows with its contents grows downwards.
local windows = {} -- every window made here, for /ffa resetpos

local function SavedSpot(f)
    local name, db = f:GetName(), ns.db
    local spot = name and db and type(db.windows) == "table" and db.windows[name]
    if type(spot) == "table" and type(spot.left) == "number" and type(spot.top) == "number" then return spot end
end

-- Put a window where the player left it. Returns false when it was never moved.
function UI.RestoreWindow(f)
    local spot = SavedSpot(f)
    if not spot then return false end
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", spot.left, spot.top)
    return true
end

-- Where the player left it, or else where the window starts out (`f.place`).
function UI.PlaceWindow(f)
    if UI.RestoreWindow(f) then return end
    f:ClearAllPoints()
    f.place(f)
end

local function OnDragStop(f)
    f:StopMovingOrSizing()
    local left, top = f:GetLeft(), f:GetTop()
    if type(left) ~= "number" or type(top) ~= "number" then return end
    -- The game may leave a dragged window hanging from another edge; hang it from its
    -- top left corner again.
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
    local name, db = f:GetName(), ns.db
    if name and db then
        if type(db.windows) ~= "table" then db.windows = {} end
        db.windows[name] = { left = left, top = top }
    end
end

local function Centre(f)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
end

ns.Command("resetpos", function()
    if ns.db then ns.db.windows = {} end
    for _, f in ipairs(windows) do UI.PlaceWindow(f) end
    ns.Print("Windows are back where they started.")
end, "/ffa resetpos - put the windows back where they started")

-- A whole window in the addon's look: hidden, movable by dragging, closed by its cross
-- and by Escape, with the panel and heading drawn. `name` is its global frame name.
-- Content goes below y = -62; the side margin used everywhere is 22.
-- `place(f)` anchors the window where it starts out (the middle of the screen when
-- left out); a spot the player dragged it to takes precedence and is remembered.
function UI.Window(name, width, height, title, place)
    local f = CreateFrame("Frame", name, UIParent)
    f:SetSize(width, height)
    f:SetScale(UI.SCALE)
    f.place = place or Centre
    UI.PlaceWindow(f)
    windows[#windows + 1] = f
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", OnDragStop)
    f:Hide()
    UI.Panel(f)
    f.header = UI.Header(f, title)
    f.close = UI.CloseButton(f)
    if name and UISpecialFrames then table.insert(UISpecialFrames, name) end -- Esc closes it
    return f
end

-- A small text button in the addon's look (dark plate, gold line, label in small capitals).
-- Returns the button; give it an OnClick script. button.label is its text.
function UI.Button(parent, width, height, label)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, height)
    local ground = UI.Solid(button, "BACKGROUND", 0, C.row)
    ground:SetAllPoints()
    UI.Outline(button, "BORDER", 0, C.border)
    button.label = UI.Text(button, UI.FONT_CAPS, 12, C.gold)
    button.label:SetPoint("CENTER", 0, 0)
    button.label:SetText(label)
    button:SetScript("OnEnter", function(self)
        ground:SetColorTexture(UI.Mix(C.row, C.gold, 0.18))
        self.label:SetTextColor(unpack(C.bright))
    end)
    button:SetScript("OnLeave", function(self)
        ground:SetColorTexture(unpack(C.row))
        self.label:SetTextColor(unpack(C.gold))
    end)
    return button
end

-- Every window is laid out at full size and shown a little smaller.
UI.SCALE = 0.85
