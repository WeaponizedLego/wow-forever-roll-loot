-- FFA Loot Wheel: the history window. Who won how much, and what: one block per player
-- with a bar that makes the shares easy to compare, for this party session or for
-- everything on record. /ffa history opens and closes it.
local ADDON, ns = ...

local History = {}
ns.History = History

local unpack = unpack or table.unpack

local UI = ns.UI
local C = UI.C
local FONT_TITLE, FONT_SMALL = UI.FONT_TITLE, UI.FONT_SMALL
local Text, Solid = UI.Text, UI.Solid

local WIDTH = 340                 -- narrower than the wheel window (400)
local MARGIN = 22                 -- the side margin every window uses
local INNER = WIDTH - 2 * MARGIN
local TOP = 88                    -- the list starts here, under the heading and the summary line
local FOOT = 52                   -- room under the list for the rule and the button
local MAX_LIST = 620 - TOP - FOOT -- the window never grows taller than the wheel window (620)
local MIN_LIST = 96               -- the empty state needs a little room too
local NAME_H, BAR_H, ITEM_H, GAP = 20, 10, 16, 12
-- Lines under a player before the rest is folded away. With three, five players who
-- all won many items still fit in the window without scrolling.
local FOLD = 3
local STEP = 3 * ITEM_H           -- how far one notch of the mouse wheel scrolls

local frame
local view = "session"            -- "session": this party session, "all": everything on record
local expanded = {}               -- players whose folded items were opened, by roster name
local blocks, rows = {}, {}       -- the widgets of the list, made once and used again
local offset, range, listHeight = 0, 0, MIN_LIST
local hovered                     -- the item line under the mouse

local function Items(n)
    return n == 1 and "1 item" or (n .. " items")
end

local function Day(t)
    return (date("%d %b", t):gsub("^0", ""))
end

-- A moment for the summary line: the time alone when it was today.
local function Moment(t)
    if date("%Y%m%d", t) == date("%Y%m%d", time()) then return date("%H:%M", t) end
    return Day(t) .. " " .. date("%H:%M", t)
end

-- Count the records per winner. `members` (roster names, may be nil) are added with
-- nothing won, so the list shows who is behind. Returns the players, most wins first,
-- each as { name, wins, items = records, newest first }, and the number of wins counted.
function History.Tally(records, members)
    local byName, list, total = {}, {}, 0
    local function player(full)
        local p = byName[full]
        if not p then
            p = { name = full, wins = 0, items = {} }
            byName[full] = p
            list[#list + 1] = p
        end
        return p
    end
    -- Newest first, so the lines shown before unfolding are a player's latest wins.
    for i = #records, 1, -1 do
        local entry = records[i]
        if entry.winner and entry.link then
            local p = player(entry.winner)
            p.wins = p.wins + 1
            p.items[#p.items + 1] = entry
            total = total + 1
        end
    end
    for _, full in ipairs(members or {}) do player(full) end
    table.sort(list, function(a, b)
        if a.wins ~= b.wins then return a.wins > b.wins end
        return a.name < b.name
    end)
    return list, total
end

----------------------------------------------------------------------
-- Window
----------------------------------------------------------------------
local Refresh

local function ShowTooltip(row)
    if not row.link or not row.link:find("|H", 1, true) then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    if pcall(GameTooltip.SetHyperlink, GameTooltip, row.link) then
        GameTooltip:Show()
    else
        GameTooltip:Hide()
    end
end

-- Move the list; `to` is how far its top is pushed up out of view.
local function ScrollTo(to)
    offset = math.max(0, math.min(to, range))
    frame.scroll:SetVerticalScroll(offset)
    -- With nothing to scroll the wheel is left to the game, so the camera still zooms.
    frame:EnableMouseWheel(range > 0)
    frame.thumb:SetShown(range > 0)
    frame.hint:SetText(range > 0 and "scroll for more" or "")
    if range > 0 then
        local size = math.max(24, listHeight * listHeight / (listHeight + range))
        frame.thumb:SetHeight(size)
        frame.thumb:ClearAllPoints()
        frame.thumb:SetPoint("TOPRIGHT", frame.scroll, "TOPRIGHT", 9, -(listHeight - size) * offset / range)
    end
end

local function CreateHistoryFrame()
    -- Panel, title, close button, dragging and Escape come with the shared window.
    local f = UI.Window("FFALootWheelHistoryFrame", WIDTH, TOP + MIN_LIST + FOOT, "Loot This Run")
    -- Beside the wheel window instead of on top of it, and hung from its top edge, so
    -- that it grows downwards when the list gets longer.
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", UIParent, "CENTER", 210, 350)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        -- The game may leave a dragged window hanging from another edge; hang it from
        -- the top again.
        local left, top = self:GetLeft(), self:GetTop()
        if left and top then
            self:ClearAllPoints()
            self:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
        end
    end)

    f.summary = Text(f, FONT_SMALL, 13, C.muted)
    f.summary:SetPoint("TOP", 0, -62)

    -- The list sits in a scroll frame: a long raid night does not fit in a little window.
    local scroll = CreateFrame("ScrollFrame", nil, f)
    scroll:SetPoint("TOPLEFT", MARGIN, -TOP)
    scroll:SetPoint("BOTTOMRIGHT", -MARGIN, FOOT)
    f.scroll = scroll
    f.content = CreateFrame("Frame", nil, scroll)
    f.content:SetSize(INNER, 1)
    scroll:SetScrollChild(f.content)
    -- The mouse wheel works anywhere over the window, not only over the list.
    f:SetScript("OnMouseWheel", function(_, delta) ScrollTo(offset - delta * STEP) end)
    -- A thin mark in the margin shows there is more and where in the list we are.
    f.thumb = Solid(f, "OVERLAY", 0, C.border)
    f.thumb:SetWidth(2)
    f.thumb:Hide()

    f.emptyTitle = Text(f, FONT_TITLE, 18, C.soft)
    f.emptyTitle:SetPoint("TOP", 0, -(TOP + 22))
    f.emptyDetail = Text(f, FONT_SMALL, 13, C.muted)
    f.emptyDetail:SetPoint("TOP", f.emptyTitle, "BOTTOM", 0, -8)
    f.emptyDetail:SetWidth(INNER)

    -- Footer: the switch between this run and everything on record.
    UI.Rule(f, "BOTTOM", 44, MARGIN)
    f.viewButton = UI.Button(f, 104, 22, "All time")
    f.viewButton:SetPoint("BOTTOMLEFT", MARGIN, 12)
    f.viewButton:SetScript("OnClick", function() History.Show(view == "all" and "session" or "all") end)
    f.hint = Text(f, FONT_SMALL, 12, C.muted)
    f.hint:SetPoint("BOTTOMRIGHT", -MARGIN, 18)

    f:SetScript("OnHide", function()
        if hovered then
            hovered = nil
            GameTooltip:Hide()
        end
    end)
    return f
end

-- A player's heading: name, count and share, and the bar under them.
local function Block(i)
    local block = blocks[i]
    if block then return block end
    block = CreateFrame("Frame", nil, frame.content)
    block:SetSize(INNER, NAME_H + BAR_H)
    block.detail = Text(block, FONT_SMALL, 13, C.soft)
    block.detail:SetPoint("TOPRIGHT", 0, -3)
    block.detail:SetJustifyH("RIGHT")
    -- The name gets the room the count leaves; a very long one is cut by the game.
    block.name = Text(block, FONT_TITLE, 16, C.ivory)
    block.name:SetPoint("TOPLEFT", 0, 0)
    block.name:SetPoint("TOPRIGHT", block.detail, "TOPLEFT", -10, 3)
    block.name:SetJustifyH("LEFT")
    block.track = Solid(block, "ARTWORK", 0, C.row)
    block.track:SetHeight(4)
    block.track:SetPoint("TOPLEFT", 0, -(NAME_H + 1))
    block.track:SetPoint("TOPRIGHT", 0, -(NAME_H + 1))
    block.fill = Solid(block, "ARTWORK", 1, C.gold)
    block.fill:SetHeight(4)
    block.fill:SetPoint("TOPLEFT", block.track, "TOPLEFT", 0, 0)

    -- The line that unfolds a player's remaining items and folds them away again.
    local more = CreateFrame("Button", nil, frame.content)
    more:SetSize(INNER, ITEM_H)
    more.label = Text(more, FONT_SMALL, 12, C.label)
    more.label:SetPoint("LEFT", 19, 0)
    more:SetScript("OnEnter", function(self) self.label:SetTextColor(unpack(C.bright)) end)
    more:SetScript("OnLeave", function(self) self.label:SetTextColor(unpack(C.label)) end)
    more:SetScript("OnClick", function(self)
        expanded[self.player] = not expanded[self.player] or nil
        Refresh()
    end)
    block.more = more

    blocks[i] = block
    return block
end

-- One won item: icon, name in its quality colour, and when it was won.
local function Row(i)
    local row = rows[i]
    if row then return row end
    row = CreateFrame("Frame", nil, frame.content)
    row:SetSize(INNER, ITEM_H)
    row:EnableMouse(true)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(13, 13)
    row.icon:SetPoint("LEFT", 0, 0)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.when = Text(row, FONT_SMALL, 12, C.muted)
    row.when:SetPoint("RIGHT", 0, 0)
    row.text = Text(row, FONT_SMALL, 13, C.ivory)
    row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.text:SetPoint("RIGHT", row.when, "LEFT", -8, 0)
    row.text:SetJustifyH("LEFT")
    row:SetScript("OnEnter", function(self)
        hovered = self
        ShowTooltip(self)
    end)
    row:SetScript("OnLeave", function(self)
        if hovered == self then hovered = nil end
        GameTooltip:Hide()
    end)
    rows[i] = row
    return row
end

-- Fill the window from the saved records. Runs when it opens and whenever a win is
-- added, the history is cleared or the group changes while it is open.
Refresh = function()
    if not frame or not frame:IsShown() or not ns.db then return end
    local session, all = ns.db.session, view == "all"
    local records = all and ns.db.history or ns.SessionHistory()
    -- Group members who have won nothing belong in the picture of a run in progress.
    -- After the run the roster is no longer that group, so it is left out.
    local members = (not all and session.open and #records > 0) and ns.roster.list or nil
    local players, total = History.Tally(records, members)
    local most = players[1] and players[1].wins or 0

    frame.header:SetText(all and "All Recorded Loot" or (session.open and "Loot This Run" or "Loot Last Run"))
    -- The button names the view it leads to.
    frame.viewButton.label:SetText(all and (session.open and "This run" or "Last run") or "All time")

    local parts = {}
    if total > 0 then parts[#parts + 1] = Items(total) end
    if all then
        if total > 0 then
            parts[#parts + 1] = #players == 1 and "1 player" or (#players .. " players")
            if records[1].t then parts[#parts + 1] = "since " .. Day(records[1].t) end
        end
    elseif (session.started or 0) > 0 and (session.open or total > 0) then
        parts[#parts + 1] = "started " .. Moment(session.started)
    end
    frame.summary:SetText(table.concat(parts, "  ·  "))

    local hoveredLink = hovered and hovered.link
    local y, used = 0, 0
    for i, p in ipairs(players) do
        local block = Block(i)
        local color = UI.ClassColor(p.name)
        block:ClearAllPoints()
        block:SetPoint("TOPLEFT", frame.content, "TOPLEFT", 0, -y)
        block.name:SetText(ns.Short(p.name))
        block.name:SetTextColor(UI.Readable(color))
        local detail = "nothing yet"
        if p.wins > 0 then detail = Items(p.wins) .. "  ·  " .. math.floor(p.wins / total * 100 + 0.5) .. "%" end
        if members and not ns.roster.info[p.name] then detail = "left the group  ·  " .. detail end
        block.detail:SetText(detail)
        block.detail:SetTextColor(unpack(p.wins > 0 and C.soft or C.muted))
        -- The bar is measured against the player with the most wins, who fills the track.
        block.fill:SetShown(p.wins > 0)
        if p.wins > 0 then
            block.fill:SetWidth(math.max(2, INNER * p.wins / most))
            block.fill:SetColorTexture(color[1], color[2], color[3], 1)
        end
        block:Show()
        y = y + NAME_H + BAR_H

        local count, open = #p.items, expanded[p.name]
        -- Folded, the last line is given to "+N more", so a block never exceeds FOLD lines.
        local lines = (open or count <= FOLD) and count or FOLD - 1
        for k = 1, lines do
            used = used + 1
            local row, entry = Row(used), p.items[k]
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", frame.content, "TOPLEFT", 0, -y)
            row.link = entry.link
            row.icon:SetTexture(UI.ItemIcon(entry.link))
            row.text:SetText(UI.ItemText(entry.link))
            row.when:SetText(entry.t and (all and Day(entry.t) or date("%H:%M", entry.t)) or "")
            row:Show()
            y = y + ITEM_H
        end
        local more = block.more
        if count > FOLD then
            more.player = p.name
            more.label:SetText(open and "show fewer" or ("+" .. (count - lines) .. " more"))
            more:ClearAllPoints()
            more:SetPoint("TOPLEFT", frame.content, "TOPLEFT", 0, -y)
            more:Show()
            y = y + ITEM_H
        else
            more:Hide()
        end
        y = y + GAP
    end
    for i = #players + 1, #blocks do
        blocks[i]:Hide()
        blocks[i].more:Hide()
    end
    for i = used + 1, #rows do rows[i]:Hide() end

    local empty = total == 0
    frame.emptyTitle:SetShown(empty)
    frame.emptyDetail:SetShown(empty)
    if empty then
        local title, detail = "No wins recorded yet", "Every item the wheel gives away is kept here."
        if not all then
            if session.open then
                title, detail = "Nothing rolled yet", "The first drop of this run will show up here."
            else
                title, detail = "No run to show", "Join a group on Free For All and its wins show up here."
            end
            if #ns.db.history > 0 then detail = "Earlier wins are under All time." end
        end
        frame.emptyTitle:SetText(title)
        frame.emptyDetail:SetText(detail)
    end

    -- The window is as tall as its list, up to the height of the wheel window; beyond
    -- that the list scrolls.
    local height = math.max(y - GAP, 1)
    listHeight = empty and MIN_LIST or math.min(math.max(height, MIN_LIST), MAX_LIST)
    frame.content:SetSize(INNER, height)
    frame:SetHeight(TOP + listHeight + FOOT)
    range = math.max(0, height - listHeight)
    ScrollTo(offset)

    -- The line under the mouse may show another item now, or be gone.
    if hovered then
        if not hovered:IsShown() then
            hovered = nil
            GameTooltip:Hide()
        elseif hovered.link ~= hoveredLink then
            ShowTooltip(hovered)
        end
    end
end

function History.Show(which)
    if not ns.db then return end
    which = (which == "all") and "all" or "session"
    if not frame then frame = CreateHistoryFrame() end
    -- A fresh look starts at the top with everything folded.
    if which ~= view or not frame:IsShown() then
        expanded, offset = {}, 0
    end
    view = which
    frame:Show()
    Refresh()
end

function History.Hide()
    if frame then frame:Hide() end
end

-- Open the window, or close it when it is already showing what was asked for.
-- Without `which` it closes whatever view is open, and opens this run's.
function History.Toggle(which)
    if frame and frame:IsShown() and (not which or which == view) then
        History.Hide()
    else
        History.Show(which)
    end
end

ns.Listen("HISTORY", function() Refresh() end)
ns.Listen("ROSTER", function() Refresh() end)

----------------------------------------------------------------------
-- /ffa history
----------------------------------------------------------------------
ns.Command("history", function(rest)
    local word, arg = (rest or ""):lower():match("^(%S*)%s*(.-)$")
    if word == "print" then
        ns.PrintHistory(tonumber(arg))
    elseif tonumber(word) then
        -- The form from before the window existed (/ffa history 5) still prints.
        ns.PrintHistory(tonumber(word))
    elseif word == "all" then
        History.Toggle("all")
    else
        History.Toggle()
    end
end, "/ffa history [all] - window with who won what this run (all: every recorded win); /ffa history print [n] lists the last wins in chat")
