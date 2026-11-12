-- FFA Loot Wheel: the wheel window and its animation.
-- Every client gets the same numbers from the leader (winner slice, position inside the
-- slice, number of turns, duration), so every wheel stops in exactly the same place.
local ADDON, ns = ...

local Wheel = {}
ns.Wheel = Wheel

local RADIUS = 150
local POINTER = math.pi / 2 -- the pointer sits at the top of the wheel
local TWO_PI = math.pi * 2
local HOLD = 4              -- seconds the result stays up before the next spin

local frame, labels, spokes = nil, {}, {}
local queue = {}
local current -- the spin being played
local hideToken = 0

local function PlaySoundSafe(id)
    if PlaySound then pcall(PlaySound, id, "SFX") end
end

-- Cut long names without splitting a UTF-8 character.
local function Truncate(text, maxChars)
    local out, n = {}, 0
    for char in text:gmatch("[\1-\127\194-\244][\128-\191]*") do
        n = n + 1
        if n > maxChars then break end
        out[n] = char
    end
    return table.concat(out)
end

----------------------------------------------------------------------
-- Window
----------------------------------------------------------------------
local function CreateWheelFrame()
    local f = CreateFrame("Frame", "FFALootWheelFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(380, 500)
    f:SetPoint("CENTER", 0, 60)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        f:SetBackdropColor(0.04, 0.04, 0.07, 0.94)
        f:SetBackdropBorderColor(1, 0.82, 0, 0.9)
    end
    f:Hide()

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 0, 0)

    f.header = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.header:SetPoint("TOP", 0, -12)
    f.header:SetText("FFA Loot Wheel")

    -- Item being rolled, with a tooltip on hover.
    local item = CreateFrame("Button", nil, f)
    item:SetSize(330, 32)
    item:SetPoint("TOP", 0, -30)
    item.icon = item:CreateTexture(nil, "ARTWORK")
    item.icon:SetSize(30, 30)
    item.icon:SetPoint("LEFT", 0, 0)
    item.text = item:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    item.text:SetPoint("LEFT", item.icon, "RIGHT", 8, 0)
    item.text:SetPoint("RIGHT", 0, 0)
    item.text:SetJustifyH("LEFT")
    item.text:SetWordWrap(false)
    item:SetScript("OnEnter", function(self)
        if self.link and self.link:find("|H", 1, true) then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            pcall(GameTooltip.SetHyperlink, GameTooltip, self.link)
            GameTooltip:Show()
        end
    end)
    item:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.item = item

    -- The wheel: a gold rim, a dark disc, spokes between the slices and one name per slice.
    local wheel = CreateFrame("Frame", nil, f)
    wheel:SetSize(RADIUS * 2, RADIUS * 2)
    wheel:SetPoint("TOP", 0, -84)
    f.wheel = wheel

    local function Disc(layer, sublevel, size, r, g, b, a)
        local tex = wheel:CreateTexture(nil, layer, nil, sublevel)
        tex:SetSize(size, size)
        tex:SetPoint("CENTER")
        tex:SetColorTexture(r, g, b, a)
        -- Round it off with a circular mask where the client supports masks.
        if wheel.CreateMaskTexture then
            local mask = wheel:CreateMaskTexture()
            mask:SetAllPoints(tex)
            local ok = pcall(mask.SetTexture, mask, "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask",
                "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            if ok then tex:AddMaskTexture(mask) end
        end
        return tex
    end
    Disc("BACKGROUND", 1, RADIUS * 2 + 10, 1, 0.82, 0, 1)
    Disc("BACKGROUND", 2, RADIUS * 2, 0.10, 0.10, 0.16, 1)
    Disc("OVERLAY", 6, 22, 1, 0.82, 0, 1) -- hub

    -- Pointer: a red needle at the top, reaching into the wheel.
    local needle = f:CreateTexture(nil, "OVERLAY", nil, 7)
    needle:SetColorTexture(1, 0.15, 0.15, 1)
    needle:SetSize(5, 34)
    needle:SetPoint("CENTER", wheel, "TOP", 0, -8)
    local cap = f:CreateTexture(nil, "OVERLAY", nil, 7)
    cap:SetColorTexture(1, 0.15, 0.15, 1)
    cap:SetSize(15, 7)
    cap:SetPoint("BOTTOM", needle, "TOP", 0, 0)

    f.result = f:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    f.result:SetPoint("TOP", wheel, "BOTTOM", 0, -16)
    f.result:SetWidth(350)
    f.result:SetWordWrap(false)

    f.info = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.info:SetPoint("TOP", f.result, "BOTTOM", 0, -8)

    f.recent = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.recent:SetPoint("BOTTOM", 0, 12)
    f.recent:SetWidth(350)
    f.recent:SetJustifyH("CENTER")

    if UISpecialFrames then table.insert(UISpecialFrames, "FFALootWheelFrame") end -- Esc closes it
    return f
end

local function EnsureFrame()
    if not frame then frame = CreateWheelFrame() end
    return frame
end

local function ItemIcon(link)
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

local function RecentText()
    local history = ns.db and ns.db.history or {}
    local lines = {}
    for i = #history, math.max(#history - 2, 1), -1 do
        lines[#lines + 1] = ns.Short(history[i].winner) .. " - " .. history[i].link
    end
    if #lines == 0 then return "" end
    return "Recent: " .. table.concat(lines, "\n")
end

----------------------------------------------------------------------
-- Drawing
----------------------------------------------------------------------
local function Layout(spin)
    local f = EnsureFrame()
    local n = #spin.names
    local fontSize = (n <= 8 and 14) or (n <= 16 and 12) or (n <= 25 and 10) or 8
    local maxChars = (n <= 12 and 14) or (n <= 25 and 10) or 7
    for i = 1, math.max(n, #labels) do
        local label, spoke = labels[i], spokes[i]
        if i <= n then
            if not label then
                label = f.wheel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
                labels[i] = label
                spoke = f.wheel:CreateLine(nil, "ARTWORK")
                spoke:SetThickness(2)
                spokes[i] = spoke
            end
            label:SetFont(STANDARD_TEXT_FONT, fontSize, "OUTLINE")
            label:SetText(Truncate(spin.names[i]:match("^[^%-]+") or spin.names[i], maxChars))
            label:SetTextColor(ns.ClassColor(spin.names[i]))
            label:Show()
            spoke:SetColorTexture(1, 0.82, 0, 0.55)
            spoke:SetShown(n > 1)
        elseif label then
            label:Hide()
            spoke:Hide()
        end
    end
    f.item.link = spin.link
    f.item.icon:SetTexture(ItemIcon(spin.link))
    f.item.text:SetText(spin.link)
    f.result:SetText("|cffaaaaaaSpinning...|r")
    f.info:SetText(n .. " players  -  roll by " .. ns.Short(spin.owner) .. (spin.test and "  -  DEMO" or ""))
    f.recent:SetText(RecentText())
end

-- Slice i covers the angles from angle+(i-1)*slice to angle+i*slice.
local function Draw(spin, angle)
    if not frame or not frame:IsShown() then return end
    local n = #spin.names
    local slice = TWO_PI / n
    local labelRadius = RADIUS * (n == 1 and 0 or 0.66)
    for i = 1, n do
        local edge = angle + (i - 1) * slice
        spokes[i]:SetStartPoint("CENTER", frame.wheel, 0, 0)
        spokes[i]:SetEndPoint("CENTER", frame.wheel, math.cos(edge) * RADIUS, math.sin(edge) * RADIUS)
        local middle = edge + slice / 2
        labels[i]:ClearAllPoints()
        labels[i]:SetPoint("CENTER", frame.wheel, "CENTER", math.cos(middle) * labelRadius, math.sin(middle) * labelRadius)
    end
end

----------------------------------------------------------------------
-- Animation
----------------------------------------------------------------------
-- The angle at time t. It always ends with the pointer `frac` of the way into the winner's slice.
local function AngleAt(spin, t)
    local slice = TWO_PI / #spin.names
    local final = POINTER - (spin.winner - 1 + spin.frac) * slice
    local progress = math.min(t / spin.duration, 1)
    local remaining = (1 - progress) ^ 4 -- fast start, long slow finish
    return final + spin.turns * TWO_PI * remaining
end

local function Finish(spin)
    spin.done = true
    local winner = spin.names[spin.winner]
    if frame then
        local label = labels[spin.winner]
        if label then
            label:SetFont(STANDARD_TEXT_FONT, 18, "OUTLINE")
            label:SetTextColor(0.3, 1, 0.3)
        end
        frame.result:SetText("|cff40ff40" .. ns.Short(winner) .. " wins!|r")
    end
    PlaySoundSafe(SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959)
    local note = ns.OnSpinFinished(spin)
    if frame then
        if note then frame.info:SetText(note) end
        frame.recent:SetText(RecentText())
    end
end

local function StartNext()
    current = table.remove(queue, 1)
    if not current then
        -- Nothing left: close the window a little later, unless a new spin shows up.
        hideToken = hideToken + 1
        local token = hideToken
        C_Timer.After(6, function()
            if token == hideToken and not current and frame and not frame:IsMouseOver() then frame:Hide() end
        end)
        return
    end
    hideToken = hideToken + 1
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
        if current.lastTick and tick ~= current.lastTick and frame:IsShown() then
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
        frame.item.text:SetText("")
        frame.result:SetText("|cffaaaaaaWaiting for loot...|r")
        frame.info:SetText(ns.active and "Free For All is on" or "Inactive (needs a group on Free For All)")
        frame.recent:SetText(RecentText())
    end
    frame:Show()
end

function Wheel.Hide()
    if frame then frame:Hide() end
end
