-- FFA Loot Wheel: the wheel window and its animation.
-- Every client gets the same numbers from the leader (winner slice, position inside the
-- slice, number of turns, duration), so every wheel stops in exactly the same place.
--
-- In even-shares mode the wheel is a pie of how many items each player has won this
-- session: the players with the fewest are lit, then the pie morphs to the new split and
-- turns the winner's slice under the pointer.
--
-- The window is drawn without any image files: discs are solid colours behind a round
-- mask, and everything that turns with the wheel (slice tints, the class-coloured rim
-- band, spokes) is made of straight lines that are moved every frame.
local ADDON, ns = ...

local Wheel = {}
ns.Wheel = Wheel

local unpack = unpack or table.unpack

local RIM = 150              -- outer radius of the wheel
local BAND = 142             -- middle of the class-coloured band
local FACE = 137             -- radius of the wheel's face
local LABEL = 92             -- how far out the names sit
local POINTER = math.pi / 2  -- the pointer sits at the top of the wheel
local TWO_PI = math.pi * 2
local HOLD = 2               -- seconds the result stays up before the window closes or the next spin starts
local WEDGE = 10             -- thickness of the lines a slice's tint is built from
local MAX_TINTED = 12        -- with more players than this the slices are too thin to tint
-- Even shares: the pie is drawn from lines at fixed angles, each coloured by the slice
-- it falls in, as the slices change size while it morphs.
local EVEN_BAND = 120        -- pieces of the rim band
local EVEN_FAN = 180         -- tint lines, one every 2 degrees
local EVEN_WEDGE = 6         -- their thickness
local EVEN_FLOOR = 0.15      -- added to every count, so a player with none keeps a sliver
local EVEN_SHOW = 0.35       -- share of the spin showing the split before the win
local EVEN_MORPH = 0.5       -- share of the spin the morph to the new split takes
local EVEN_TURN = 1.2        -- radians the pie turns while settling

local UI = ns.UI
local C = UI.C
local FONT_TITLE, FONT_CAPS, FONT_SMALL = UI.FONT_TITLE, UI.FONT_CAPS, UI.FONT_SMALL
local Mix, Readable, SetFont, Text, Solid, Diamond, Disc = UI.Mix, UI.Readable, UI.SetFont, UI.Text, UI.Solid, UI.Diamond, UI.Disc
local QualityColor, ItemText, Truncate = UI.QualityColor, UI.ItemText, UI.Truncate

local frame, labels, spokes = nil, {}, {}
local bandLines, wedgeLines = {}, {}
local band, wedges = {}, {} -- what the lines stand for in the spin being shown
local queue = {}
local current -- the spin being played

local function PlaySoundSafe(id)
    if PlaySound then pcall(PlaySound, id, "SFX") end
end

local function SliceColor(spin, i)
    return UI.ClassColor(spin.names[i], i)
end

----------------------------------------------------------------------
-- Window
----------------------------------------------------------------------
local function CreateWheelFrame()
    -- Panel, title, close button, dragging and Escape come with the shared window.
    local f = UI.Window("FFALootWheelFrame", 400, 620, "FFA Loot Wheel")

    -- Item being rolled: icon in a quality-coloured border, name, and a line under it.
    local item = CreateFrame("Button", nil, f)
    item:SetSize(356, 42)
    item:SetPoint("TOP", 0, -66)
    item.border = Solid(item, "BACKGROUND", 0, C.ivory)
    item.border:SetSize(42, 42)
    item.border:SetPoint("LEFT")
    item.icon = item:CreateTexture(nil, "ARTWORK")
    item.icon:SetSize(38, 38)
    item.icon:SetPoint("CENTER", item.border)
    item.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    item.text = Text(item, FONT_TITLE, 19, C.ivory)
    item.text:SetPoint("TOPLEFT", item.border, "TOPRIGHT", 12, -1)
    item.text:SetPoint("TOPRIGHT", item, "TOPRIGHT", 0, -1)
    item.text:SetJustifyH("LEFT")
    item.sub = Text(item, FONT_SMALL, 13, C.muted)
    item.sub:SetPoint("BOTTOMLEFT", item.border, "BOTTOMRIGHT", 12, 2)
    item.sub:SetPoint("BOTTOMRIGHT", item, "BOTTOMRIGHT", 0, 2)
    item.sub:SetJustifyH("LEFT")
    item:SetScript("OnEnter", function(self) UI.ItemTooltip(self, self.link) end)
    item:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- Right-click puts the item on the blacklist (the spin in progress still finishes).
    item:RegisterForClicks("RightButtonUp")
    item:SetScript("OnClick", function(self, button)
        if button ~= "RightButton" or not self.link or not self.link:find("|H", 1, true) then return end -- the demo item is no real item
        ns.ToggleBlacklist(self.link)
        if self:IsMouseOver() then UI.ItemTooltip(self, self.link) end
    end)
    f.item = item

    -- The wheel. From the outside in: gold rim, class-coloured band, a dark gap, the face.
    local wheel = CreateFrame("Frame", nil, f)
    wheel:SetSize(RIM * 2, RIM * 2)
    wheel:SetPoint("TOP", 0, -140)
    f.wheel = wheel
    Disc(wheel, "BACKGROUND", -8, RIM * 2, C.gold)
    Disc(wheel, "BACKGROUND", -7, RIM * 2 - 4, C.border)
    -- (the band's lines are on BORDER, the slice tints on ARTWORK 1, the spokes on ARTWORK 3)
    Disc(wheel, "ARTWORK", -2, 278, C.gap)
    Disc(wheel, "ARTWORK", -1, FACE * 2, C.face)

    -- A thin ring around the hub. It does not turn, so it is drawn once.
    for i = 0, 35 do
        local a, b = i * TWO_PI / 36, (i + 1) * TWO_PI / 36
        local arc = wheel:CreateLine(nil, "ARTWORK", nil, 4)
        arc:SetThickness(1)
        arc:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 0.35)
        arc:SetStartPoint("CENTER", wheel, math.cos(a) * 44, math.sin(a) * 44)
        arc:SetEndPoint("CENTER", wheel, math.cos(b) * 44, math.sin(b) * 44)
    end
    Disc(wheel, "OVERLAY", 4, 30, C.border)
    Disc(wheel, "OVERLAY", 5, 24, C.gold)
    Disc(wheel, "OVERLAY", 6, 8, C.hub)

    -- Pointer: an ember diamond under a small gold cap, reaching into the rim.
    local pointer = CreateFrame("Frame", nil, f)
    pointer:SetSize(30, 30)
    pointer:SetPoint("CENTER", wheel, "TOP", 0, 0)
    pointer:SetFrameLevel((wheel:GetFrameLevel() or 0) + 5)
    Diamond(pointer, "ARTWORK", 0, 20, C.outline):SetPoint("CENTER")
    Diamond(pointer, "ARTWORK", 1, 18, C.emberEdge):SetPoint("CENTER")
    Diamond(pointer, "ARTWORK", 2, 14, C.ember):SetPoint("CENTER")
    local capEdge = Solid(pointer, "ARTWORK", 3, C.outline)
    capEdge:SetSize(28, 9)
    capEdge:SetPoint("CENTER", 0, 13)
    local cap = Solid(pointer, "ARTWORK", 4, C.gold)
    cap:SetSize(26, 7)
    cap:SetPoint("CENTER", 0, 13)

    -- Under the wheel: a small label, the big line and a line of detail.
    f.statusLabel = Text(f, FONT_CAPS, 12, C.label)
    f.statusLabel:SetPoint("TOP", wheel, "BOTTOM", 0, -16)
    f.result = Text(f, FONT_TITLE, 24, C.muted)
    f.result:SetPoint("TOP", f.statusLabel, "BOTTOM", 0, -6)
    f.info = Text(f, FONT_SMALL, 14, C.muted)
    f.info:SetPoint("TOP", f.result, "BOTTOM", 0, -7)
    f.info:SetWidth(356)

    -- Footer: the win before this one.
    local footRule = Solid(f, "ARTWORK", 0, C.hairline)
    footRule:SetHeight(1)
    footRule:SetPoint("BOTTOMLEFT", 22, 40)
    footRule:SetPoint("BOTTOMRIGHT", -22, 40)
    f.recentLabel = Text(f, FONT_CAPS, 11, C.label)
    f.recentLabel:SetPoint("BOTTOMLEFT", 22, 18)
    f.recentLabel:SetText("Last win")
    f.recent = Text(f, FONT_SMALL, 13, C.soft)
    f.recent:SetPoint("BOTTOMRIGHT", -22, 18)
    f.recent:SetPoint("BOTTOMLEFT", f.recentLabel, "BOTTOMRIGHT", 12, 0)
    f.recent:SetJustifyH("RIGHT")

    return f
end

local function EnsureFrame()
    if not frame then frame = CreateWheelFrame() end
    return frame
end

local function ShowLastWin()
    local history = ns.db and ns.db.history or {}
    local last = history[#history]
    frame.recentLabel:SetShown(last ~= nil)
    frame.recent:SetText(last and (ns.Short(last.winner) .. "  ·  " .. ItemText(last.link)) or "")
end

-- The line under the item's name: its quality and, once known, who picked it up.
local function ShowItemLine(spin)
    local _, quality = QualityColor(spin.link)
    local parts = {}
    if quality and _G["ITEM_QUALITY" .. quality .. "_DESC"] then parts[#parts + 1] = _G["ITEM_QUALITY" .. quality .. "_DESC"] end
    local holder = ns.HolderName and ns.HolderName(spin)
    if holder then parts[#parts + 1] = "picked up by " .. ns.Short(holder) end
    if spin.test then parts[#parts + 1] = "demo" end
    frame.item.sub:SetText(table.concat(parts, "  ·  "))
end

----------------------------------------------------------------------
-- Drawing
----------------------------------------------------------------------
local function Line(pool, i, layer, sublevel, thickness)
    local line = pool[i]
    if not line then
        line = frame.wheel:CreateLine(nil, layer, nil, sublevel)
        pool[i] = line
    end
    line:SetThickness(thickness)
    line:Show()
    return line
end

-- Colour the turning parts. While spinning every slice shows its class colour; once
-- the wheel has stopped the winner's slice is lit and the others fade back.
local function Paint(spin)
    local n = #spin.names
    local done = spin.done
    local fontSize = (n <= 8 and 16) or (n <= 16 and 13) or (n <= 25 and 11) or 9
    for i = 1, n do
        local color = spin.colors[i]
        local won = done and i == spin.winner
        local out = not done and spin.up and not spin.up[i] -- even shares: not among the fewest
        if won then
            SetFont(labels[i], FONT_TITLE, fontSize + (n <= 8 and 5 or 3))
            labels[i]:SetTextColor(unpack(C.bright))
        elseif done or out then
            SetFont(labels[i], FONT_TITLE, fontSize - 1)
            labels[i]:SetTextColor(Mix({ Readable(color) }, C.grey, 0.4))
        else
            SetFont(labels[i], FONT_TITLE, fontSize)
            labels[i]:SetTextColor(Readable(color))
        end
    end
    for _, part in ipairs(band) do
        local color = spin.colors[part.slice]
        local out = not done and spin.up and not spin.up[part.slice]
        if (done and part.slice ~= spin.winner) or out then
            part.line:SetColorTexture(Mix(C.face, color, 0.35))
        else
            part.line:SetColorTexture(color[1], color[2], color[3], 1)
        end
    end
    for _, part in ipairs(wedges) do
        local share = 0.14
        if done then
            share = (part.slice == spin.winner) and 0.34 or 0.05
        elseif spin.up then
            share = spin.up[part.slice] and 0.22 or 0.05
        end
        part.line:SetColorTexture(Mix(C.face, spin.colors[part.slice], share))
    end
end

local function Layout(spin)
    local f = EnsureFrame()
    local n = #spin.names
    local slice = TWO_PI / n
    local maxChars = (n <= 12 and 14) or (n <= 25 and 10) or 7
    spin.colors = {}

    for i = 1, math.max(n, #labels) do
        if i <= n then
            spin.colors[i] = SliceColor(spin, i)
            if not labels[i] then
                labels[i] = Text(f.wheel, FONT_TITLE, 16, C.ivory)
                spokes[i] = f.wheel:CreateLine(nil, "ARTWORK", nil, 3)
                spokes[i]:SetThickness(1.5)
                spokes[i]:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 0.75)
            end
            labels[i]:SetText(Truncate(spin.names[i]:match("^[^%-]+") or spin.names[i], maxChars))
            labels[i]:Show()
            spokes[i]:SetShown(n > 1)
        elseif labels[i] then
            labels[i]:Hide()
            spokes[i]:Hide()
        end
    end

    if spin.even then
        -- After the win: the winner has one more. Up: the players with the fewest.
        spin.after, spin.up = {}, {}
        local fewest = math.huge
        for i = 1, n do
            spin.after[i] = spin.even[i] + (i == spin.winner and 1 or 0)
            fewest = math.min(fewest, spin.even[i])
        end
        for i = 1, n do if spin.even[i] == fewest then spin.up[i] = true end end
        band, wedges = {}, {}
        for k = 0, EVEN_BAND - 1 do
            band[#band + 1] = { line = Line(bandLines, #band + 1, "BORDER", 0, 6), slice = 1,
                from = k * TWO_PI / EVEN_BAND, to = (k + 1) * TWO_PI / EVEN_BAND }
        end
        for k = 0, EVEN_FAN - 1 do
            wedges[#wedges + 1] = { line = Line(wedgeLines, #wedges + 1, "ARTWORK", 1, EVEN_WEDGE), slice = 1,
                at = k * TWO_PI / EVEN_FAN, side = 0, from = 0 }
        end
        for i = #band + 1, #bandLines do bandLines[i]:Hide() end
        for i = #wedges + 1, #wedgeLines do wedgeLines[i]:Hide() end
    else
    -- The class-coloured band: each slice's arc as a few short straight pieces.
    band = {}
    local pieces = math.max(1, math.floor(60 / n))
    for i = 1, n do
        for k = 0, pieces - 1 do
            band[#band + 1] = {
                line = Line(bandLines, #band + 1, "BORDER", 0, 6),
                slice = i,
                from = (i - 1) * slice + k * slice / pieces,
                to = (i - 1) * slice + (k + 1) * slice / pieces,
            }
        end
    end
    for i = #band + 1, #bandLines do bandLines[i]:Hide() end

    -- The tint of each slice: a fan of thick lines from the hub to the edge of the face.
    -- The two outermost lines of a slice run alongside its spokes (`side`), so the tint
    -- ends exactly on them. A line between them starts only where the slice has become
    -- wide enough to hold it (`from`), or it would stick out into the next slice near
    -- the hub; closer in, the two side lines cover the slice by themselves.
    wedges = {}
    if n <= MAX_TINTED then
        local steps = math.max(1, math.ceil(slice / math.rad(4)))
        for i = 1, n do
            local start = (i - 1) * slice
            wedges[#wedges + 1] = { line = Line(wedgeLines, #wedges + 1, "ARTWORK", 1, WEDGE), slice = i, at = start, side = 1, from = 0 }
            wedges[#wedges + 1] = { line = Line(wedgeLines, #wedges + 1, "ARTWORK", 1, WEDGE), slice = i, at = start + slice, side = -1, from = 0 }
            for k = 1, steps - 1 do
                local offset = k * slice / steps
                local toSpoke = math.min(offset, slice - offset, math.pi / 2)
                wedges[#wedges + 1] = {
                    line = Line(wedgeLines, #wedges + 1, "ARTWORK", 1, WEDGE), slice = i, at = start + offset, side = 0,
                    from = math.min((WEDGE / 2) / math.sin(toSpoke), FACE - 1),
                }
            end
        end
    end
    for i = #wedges + 1, #wedgeLines do wedgeLines[i]:Hide() end
    end

    Paint(spin)

    local color = QualityColor(spin.link)
    f.item.link = spin.link
    f.item.border:SetColorTexture(color[1], color[2], color[3], 1)
    f.item.icon:SetTexture(UI.ItemIcon(spin.link))
    f.item.text:SetText(ItemText(spin.link))
    ShowItemLine(spin)
    f.statusLabel:SetText(spin.even and "Even shares" or "Spinning")
    SetFont(f.result, FONT_TITLE, 24)
    f.result:SetTextColor(unpack(C.muted))
    f.result:SetText(spin.even and "Fewest items gets it" or "Who gets it?")
    f.info:SetTextColor(unpack(C.muted))
    f.info:SetText(n .. " players  ·  " .. (spin.even and "even shares  ·  " or "") .. "roll by " .. ns.Short(spin.owner))
    ShowLastWin()
end

-- Even shares: where each slice starts and how wide it is, `morph` of the way (0 to 1)
-- from the split before the win to the split after it. Together they go round once.
local function EvenSlices(spin, morph)
    local n, weights, total = #spin.names, {}, 0
    for i = 1, n do
        weights[i] = spin.even[i] + (spin.after[i] - spin.even[i]) * morph + EVEN_FLOOR
        total = total + weights[i]
    end
    local starts, widths, at = {}, {}, 0
    for i = 1, n do
        starts[i], widths[i] = at, weights[i] / total * TWO_PI
        at = at + widths[i]
    end
    return starts, widths
end

local function DrawEven(spin, angle)
    local wheel = frame.wheel
    local n = #spin.names
    local morph = spin.morph or 0
    local starts, widths = EvenSlices(spin, morph)
    local counts = morph < 0.5 and spin.even or spin.after
    for i = 1, n do
        local edge = angle + starts[i]
        spokes[i]:SetStartPoint("CENTER", wheel, 0, 0)
        spokes[i]:SetEndPoint("CENTER", wheel, math.cos(edge) * FACE, math.sin(edge) * FACE)
        local middle = edge + widths[i] / 2
        labels[i]:SetText((spin.names[i]:match("^[^%-]+") or spin.names[i]) .. "  " .. counts[i])
        labels[i]:ClearAllPoints()
        labels[i]:SetPoint("CENTER", wheel, "CENTER", math.cos(middle) * LABEL, math.sin(middle) * LABEL)
    end
    -- The parts are in order of angle, so the slice they fall in only moves forward.
    local function assign(parts, mid)
        local i = 1
        for _, part in ipairs(parts) do
            local at = mid(part)
            while i < n and at >= starts[i] + widths[i] do i = i + 1 end
            part.slice = i
        end
    end
    assign(band, function(part) return (part.from + part.to) / 2 end)
    assign(wedges, function(part) return part.at end)
    for _, part in ipairs(band) do
        local a, b = angle + part.from, angle + part.to
        part.line:SetStartPoint("CENTER", wheel, math.cos(a) * BAND, math.sin(a) * BAND)
        part.line:SetEndPoint("CENTER", wheel, math.cos(b) * BAND, math.sin(b) * BAND)
    end
    for _, part in ipairs(wedges) do
        local a = angle + part.at
        part.line:SetStartPoint("CENTER", wheel, 0, 0)
        part.line:SetEndPoint("CENTER", wheel, math.cos(a) * FACE, math.sin(a) * FACE)
    end
    Paint(spin)
end

-- Slice i covers the angles from angle+(i-1)*slice to angle+i*slice.
local function Draw(spin, angle)
    if not frame or not frame:IsShown() then return end
    if spin.even then return DrawEven(spin, angle) end
    local wheel = frame.wheel
    local n = #spin.names
    local slice = TWO_PI / n
    for i = 1, n do
        local edge = angle + (i - 1) * slice
        spokes[i]:SetStartPoint("CENTER", wheel, 0, 0)
        spokes[i]:SetEndPoint("CENTER", wheel, math.cos(edge) * FACE, math.sin(edge) * FACE)
        local middle = edge + slice / 2
        labels[i]:ClearAllPoints()
        labels[i]:SetPoint("CENTER", wheel, "CENTER", math.cos(middle) * LABEL, math.sin(middle) * LABEL)
    end
    for _, part in ipairs(band) do
        local a, b = angle + part.from, angle + part.to
        part.line:SetStartPoint("CENTER", wheel, math.cos(a) * BAND, math.sin(a) * BAND)
        part.line:SetEndPoint("CENTER", wheel, math.cos(b) * BAND, math.sin(b) * BAND)
    end
    for _, part in ipairs(wedges) do
        local a = angle + part.at
        local x, y = math.cos(a), math.sin(a)
        -- A side line is shifted half its thickness into its own slice.
        local dx, dy = -y * part.side * WEDGE / 2, x * part.side * WEDGE / 2
        part.line:SetStartPoint("CENTER", wheel, x * part.from + dx, y * part.from + dy)
        part.line:SetEndPoint("CENTER", wheel, x * FACE + dx, y * FACE + dy)
    end
end

----------------------------------------------------------------------
-- Animation
----------------------------------------------------------------------
-- The angle at time t. It always ends with the pointer `frac` of the way into the winner's slice.
local function Smooth(x)
    x = math.min(math.max(x, 0), 1)
    return x * x * (3 - 2 * x)
end

-- Even shares: the split before the win, then the morph to the split after it, while the
-- pie turns the winner's slice to the middle of the pointer. Sets spin.morph.
local function EvenAngleAt(spin, t)
    local progress = math.min(t / spin.duration, 1)
    spin.morph = Smooth((progress - EVEN_SHOW) / EVEN_MORPH)
    local starts, widths = EvenSlices(spin, spin.morph)
    local middle = starts[spin.winner] + widths[spin.winner] / 2
    local settle = Smooth(progress / (EVEN_SHOW + EVEN_MORPH))
    return POINTER - middle + EVEN_TURN * (1 - settle)
end

local function AngleAt(spin, t)
    if spin.even then return EvenAngleAt(spin, t) end
    local slice = TWO_PI / #spin.names
    local final = POINTER - (spin.winner - 1 + spin.frac) * slice
    local progress = math.min(t / spin.duration, 1)
    local remaining = (1 - progress) ^ 4 -- fast start, long slow finish
    return final + spin.turns * TWO_PI * remaining
end

local function Finish(spin)
    spin.done = true
    local winner = spin.names[spin.winner]
    PlaySoundSafe(SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959)
    local note = ns.OnSpinFinished(spin)
    if not frame then return end
    Paint(spin)
    frame.statusLabel:SetText(spin.test and "Demo winner" or "Winner")
    SetFont(frame.result, FONT_TITLE, 28)
    frame.result:SetTextColor(Readable(spin.colors[spin.winner]))
    frame.result:SetText(ns.Short(winner))
    if (frame.result:GetStringWidth() or 0) > 356 then SetFont(frame.result, FONT_TITLE, 21) end
    frame.info:SetTextColor(unpack(C.ivory))
    frame.info:SetText(note or "")
    ShowItemLine(spin)
end

local function StartNext()
    current = table.remove(queue, 1)
    if not current then
        -- Nothing left to spin: the result has had its time on screen, so close.
        if frame then frame:Hide() end
        return
    end
    current.elapsed, current.done, current.lastTick = 0, false, nil
    Layout(current)
    frame:Show()
    Draw(current, AngleAt(current, 0))
end

-- The driver is separate from the window, so a spin still finishes (and gets
-- recorded and announced) if the player closes the window half way.
local driver = CreateFrame("Frame")
driver:Hide()
driver:SetScript("OnUpdate", function(self, elapsed)
    if not current then
        self:Hide()
        return
    end
    current.elapsed = current.elapsed + elapsed
    if not current.done then
        local angle = AngleAt(current, current.elapsed)
        Draw(current, angle)
        -- Tick each time a spoke passes the pointer.
        local tick = math.floor((POINTER - angle) / (TWO_PI / #current.names))
        if current.lastTick and tick ~= current.lastTick and frame:IsShown() and not current.even then
            PlaySoundSafe(SOUNDKIT and SOUNDKIT.U_CHAT_SCROLL_BUTTON or 1115)
        end
        current.lastTick = tick
        if current.elapsed >= current.duration then Finish(current) end
    elseif current.elapsed >= current.duration + HOLD then
        StartNext()
    end
end)

function Wheel.Enqueue(spin)
    if #spin.names == 0 or not spin.names[spin.winner] then return end
    queue[#queue + 1] = spin
    if not current then StartNext() end
    driver:Show()
end

function Wheel.Show()
    EnsureFrame()
    if not current then
        frame.statusLabel:SetText(ns.active and "Free For All is on" or "Inactive")
        SetFont(frame.result, FONT_TITLE, 24)
        frame.result:SetTextColor(unpack(C.muted))
        frame.result:SetText("Waiting for loot")
        frame.info:SetTextColor(unpack(C.muted))
        frame.info:SetText(ns.active and "The next drop spins here" or "Needs a group on Free For All")
        ShowLastWin()
    end
    frame:Show()
    if current then Draw(current, AngleAt(current, current.elapsed)) end
end

function Wheel.Hide()
    if frame then frame:Hide() end
end
