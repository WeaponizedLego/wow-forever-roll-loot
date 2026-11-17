-- FFA Loot Wheel: handing won items over.
--
-- A roll often ends with the item in the wrong bags: whoever looted it holds it, somebody
-- else won it. This part keeps a ledger of those hand-overs (saved, so it survives a
-- reload). When a trade opens with a player we hold items for, it puts them into the
-- trade window and shows a small list beside it. /ffa trade shows the whole ledger.
--
-- How an item gets into the trade window: it is picked up from its bag slot
-- (C_Container.PickupContainerItem) and dropped on a free trade slot (ClickTradeButton),
-- the way a player drags it. C_Container.UseContainerItem (a right-click) is not used:
-- the game keeps that one for its own code, and outside a trade it would equip the item.
-- Whether the game takes the drop from an addon without a click cannot be known in
-- advance, so the list has a Put in button for every item that did not go in: a click
-- is allowed what a script may not be.
--
-- When a hand-over counts as done: the game's "Trade complete." message, for the items
-- that were in the window when a side last accepted. Changing an item withdraws the
-- acceptance, so those are exactly the items that changed hands. Should the message
-- never come, the bags are compared two seconds after the window closed.
local ADDON, ns = ...

local Trade = {}
ns.Trade = Trade

local unpack = unpack or table.unpack

local UI = ns.UI
local C = UI.C

local KEEP = 200   -- hand-overs kept in the saved ledger
local EXPIRE = 24 * 3600 -- an open hand-over this old is closed at the next login
local WAIT = 1.5   -- seconds the game gets to show an item that was dropped on a trade slot
local MARGIN = 22  -- the side margin every window uses
local ROW_H = 36   -- one item line of a list
local HOW = { trade = "traded", hand = "marked done", dropped = "dropped", expired = "expired" }

local trade        -- the trade in progress, or the last one
local popup, window
local lastPut      -- when an item was last moved, and whether a click did it

----------------------------------------------------------------------
-- What the game gives us
----------------------------------------------------------------------
-- A text from the game, or nil when it is hidden from addons or is no text at all.
local function Plain(value)
    if ns.IsSecret(value) or type(value) ~= "string" or value == "" then return nil end
    return value
end

local function Number(value, fallback)
    if ns.IsSecret(value) or type(value) ~= "number" then return fallback end
    return value
end

local function Yes(value)
    return not ns.IsSecret(value) and (value == true or value == 1)
end

-- Call a game function that may be missing on this client or may refuse. Returns what
-- it returned, or nothing.
local function Try(fn, ...)
    if not fn then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
end

local function Tint(color, text)
    return UI.ColorCode(unpack(color)) .. text .. "|r"
end

----------------------------------------------------------------------
-- The ledger
----------------------------------------------------------------------
-- ns.db.trades is a list, oldest first. One hand-over:
--   kind    "give": I hold it and `who` won it.  "get": `who` holds it and I won it.
--   who     the other player's roster name
--   link    the item's link as the roll announced it (for showing)
--   key     ns.ItemKey(link) (for finding it in bags and in the trade window)
--   t       when it came to be owed
--   roll    the roll's id
--   done    nil while it is open, then "trade", "hand" (ticked off by hand), "dropped",
--           or "expired" (still open a day later, closed at login)
--   doneAt  when that was

-- The open hand-overs of one kind, oldest first; with `who`, only those with that player.
local function Pending(kind, who)
    local found = {}
    for _, entry in ipairs(ns.db and ns.db.trades or {}) do
        if not entry.done and entry.kind == kind and (not who or entry.who == who) then found[#found + 1] = entry end
    end
    return found
end
Trade.Pending = Pending

-- Keep the ledger short. Settled hand-overs go first; open ones only when nothing else is left.
local function Trim()
    local trades = ns.db.trades
    while #trades > KEEP do
        local oldest = 1
        for i, entry in ipairs(trades) do
            if entry.done then
                oldest = i
                break
            end
        end
        table.remove(trades, oldest)
    end
end

local Changed -- redraws whatever is open; defined with the windows

-- Close a hand-over: "trade", "hand" or "dropped".
function Trade.Settle(entry, how)
    if entry.done then return end
    entry.done, entry.doneAt = how, time()
    ns.Log("hand-over " .. how .. ": " .. tostring(entry.key) .. " " .. entry.kind .. " " .. tostring(entry.who))
    Changed()
end

-- A win with a known holder: is it a hand-over that involves me?
local function Record(win)
    if not ns.IsEnabled() or not ns.db or not ns.db.trades then return end
    local me, winner, holder, link = ns.PlayerFull(), win.winner, win.holder, win.link
    if not me or not winner or not holder or not link or winner == holder then return end
    local kind, who
    if holder == me then
        kind, who = "give", winner
    elseif winner == me then
        kind, who = "get", holder
    else
        return
    end
    local key, trades = ns.ItemKey(link), ns.db.trades
    -- One roll is one hand-over, however often we are told about it.
    for i = #trades, 1, -1 do
        local entry = trades[i]
        if time() - entry.t > 3600 then break end
        if win.id and entry.roll == win.id and entry.key == key then return end
    end
    trades[#trades + 1] = { kind = kind, who = who, link = link, key = key, t = time(), roll = win.id }
    Trim()
    if kind == "give" then
        ns.Print("You are holding " .. link .. " for " .. ns.Colored(who) .. ". Open a trade with them and " ..
            (ns.db.tradeAuto ~= false and "it is put in for you." or "click Put in."))
    end
    Changed()
end

ns.Listen("WIN", Record)
ns.Listen("HOLDER", Record)

----------------------------------------------------------------------
-- Bags and the trade window
----------------------------------------------------------------------
-- Every stack in my bags, by item key: { bag, slot, id, count, locked, bound }.
local function Bags()
    local byKey, api = {}, C_Container
    if not (api and api.GetContainerNumSlots and api.GetContainerItemInfo) then return byKey end
    for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 do
        for slot = 1, Number(Try(api.GetContainerNumSlots, bag), 0) do
            local info = Try(api.GetContainerItemInfo, bag, slot)
            local link = not ns.IsSecret(info) and type(info) == "table" and Plain(info.hyperlink)
            if link then
                local key = ns.ItemKey(link)
                byKey[key] = byKey[key] or {}
                table.insert(byKey[key], {
                    bag = bag, slot = slot, id = bag * 1000 + slot,
                    count = Number(info.stackCount, 1), locked = Yes(info.isLocked), bound = Yes(info.isBound),
                })
            end
        end
    end
    return byKey
end

local function Count(stacks)
    local n = 0
    for _, stack in ipairs(stacks or {}) do n = n + stack.count end
    return n
end

-- For the ledger window: can this item still be handed over?
local function BagState(stacks)
    if not stacks or #stacks == 0 then return Tint(C.bad, "not in your bags") end
    for _, stack in ipairs(stacks) do
        if not stack.bound then return Tint(C.good, "in your bags") end
    end
    return Tint(C.bad, "soulbound")
end

-- What one side of the trade window holds: item key -> how many, and the slots in use.
-- Only the first six slots change hands; the seventh is "will not be traded".
local function Side(linkOf, infoOf)
    local counts, taken = {}, {}
    for i = 1, MAX_TRADABLE_ITEMS or 6 do
        local link = Plain(Try(linkOf, i))
        local name, _, count = Try(infoOf, i)
        if link then
            local key = ns.ItemKey(link)
            counts[key] = (counts[key] or 0) + math.max(Number(count, 1), 1)
        end
        -- An item whose link is not known yet still fills its slot.
        if link or ns.IsSecret(name) or name ~= nil then taken[i] = true end
    end
    return counts, taken
end

-- The trade partner as a roster name. The game calls them the unit "NPC", as its own
-- trade window does; the name on that window is the second source. Someone who has left
-- the group is in no roster, so their name is taken as the game gives it.
local function Partner()
    local full = Try(ns.FullName, "NPC")
    if full then return ns.Resolve(full) or full end
    local label = TradeFrameRecipientNameText
    local text = label and Plain(Try(label.GetText, label))
    if text then return ns.Resolve(text) or (text:gsub(" ", "-", 1)) end
end

-- Where everything between me and the trade partner stands right now. Returns the items
-- I owe them and the items they owe me, each as { entry, state }:
--   "in"       in the trade window
--   "ready"    in my bags, with a free trade slot (`stack` and `slot` say which)
--   "moving"   on its way into the window
--   "full"     in my bags, but no trade slot is free
--   "bound"    soulbound
--   "missing"  not in my bags
--   "wait"     (theirs) not in the window yet
local function Survey()
    local mine, taken = Side(GetTradePlayerItemLink, GetTradePlayerItemInfo)
    local theirs = Side(GetTradeTargetItemLink, GetTradeTargetItemInfo)
    local bags, now = Bags(), GetTime()
    local free, used = {}, {}
    for i = 1, MAX_TRADABLE_ITEMS or 6 do
        -- A slot we dropped something on a moment ago is not free, though the game does not show it yet.
        if not taken[i] and not (trade.claimed[i] and now - trade.claimed[i] < WAIT) then free[#free + 1] = i end
    end
    local gives, gets = {}, {}
    for _, entry in ipairs(Pending("give", trade.partner)) do
        local item = { entry = entry }
        if (mine[entry.key] or 0) > 0 then
            mine[entry.key] = mine[entry.key] - 1
            item.state = "in"
        else
            local bound, moving
            for _, stack in ipairs(bags[entry.key] or {}) do
                if stack.bound then
                    bound = true
                elseif stack.locked or (trade.busy[stack.id] and now - trade.busy[stack.id] < WAIT) then
                    moving = true
                elseif (used[stack.id] or 0) < stack.count then
                    -- Two wins of the same item must not both point at one copy.
                    used[stack.id] = (used[stack.id] or 0) + 1
                    item.stack = stack
                    break
                end
            end
            if item.stack then
                item.slot = table.remove(free, 1)
                item.state = item.slot and "ready" or "full"
            else
                item.state = (moving and "moving") or (bound and "bound") or "missing"
            end
        end
        gives[#gives + 1] = item
    end
    for _, entry in ipairs(Pending("get", trade.partner)) do
        local there = (theirs[entry.key] or 0) > 0
        if there then theirs[entry.key] = theirs[entry.key] - 1 end
        gets[#gets + 1] = { entry = entry, state = there and "in" or "wait" }
    end
    return gives, gets
end

local function CursorBusy()
    local kind = Try(GetCursorInfo)
    return ns.IsSecret(kind) or kind ~= nil
end

-- Is the item on the cursor the one we meant to pick up?
local function Holding(key)
    local kind, _, link = Try(GetCursorInfo)
    if ns.IsSecret(kind) or kind ~= "item" then return false end
    link = Plain(link)
    return not link or ns.ItemKey(link) == key
end

-- Move one "ready" item from its bag slot onto its trade slot.
local function PutIn(item, byClick)
    local api, stack = C_Container, item.stack
    if not (api and api.PickupContainerItem and ClickTradeButton and ClearCursor and GetCursorInfo) then return end
    if CursorBusy() then return end -- the player is carrying something; it is not ours to drop
    lastPut = { t = GetTime(), click = byClick }
    if stack.count > 1 then
        Try(api.SplitContainerItem, stack.bag, stack.slot, 1) -- one win is one item, not the whole stack
    else
        Try(api.PickupContainerItem, stack.bag, stack.slot)
    end
    if Holding(item.entry.key) then
        Try(ClickTradeButton, item.slot)
        trade.claimed[item.slot], trade.busy[stack.id] = lastPut.t, lastPut.t
    end
    -- Whatever happened, nothing stays on the cursor: a refused item drops back into its slot.
    if CursorBusy() then pcall(ClearCursor) end
end

-- The game stopped something this addon did. If that was our own attempt to move an
-- item without a click, stop trying: the button in the list does it from then on.
local function Refused(addon)
    if ns.IsSecret(addon) or addon ~= ADDON or not lastPut or GetTime() - lastPut.t > 1 then return end
    local byClick = lastPut.click
    lastPut = nil
    ns.Log("the game refused to move an item into the trade (click: " .. tostring(byClick) .. ")")
    if byClick then
        ns.Print("The game does not let this addon put the item into the trade. Drag it over yourself.")
    elseif ns.db then
        ns.db.tradeAuto = false
        ns.Print("The game does not let an addon put items into a trade by itself. From now on the Put in button beside the trade window does it. (/ffa trade auto on tries again.)")
    end
end

ns.On("ADDON_ACTION_FORBIDDEN", Refused)
ns.On("ADDON_ACTION_BLOCKED", Refused)

----------------------------------------------------------------------
-- Lists: the look both windows share
----------------------------------------------------------------------
local function ShowTooltip(row)
    local link = row.link
    if type(link) ~= "string" or not link:find("|H", 1, true) then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    if pcall(GameTooltip.SetHyperlink, GameTooltip, link) then
        GameTooltip:Show()
    else
        GameTooltip:Hide()
    end
end

-- One item: icon, name, a line of detail, and room for two buttons on the right.
local function MakeRow(f)
    local row = CreateFrame("Frame", nil, f)
    row:SetSize(f.inner, ROW_H - 6)
    row:EnableMouse(true)
    row.link = ""
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(28, 28)
    row.icon:SetPoint("LEFT", 0, 0)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.title = UI.Text(row, UI.FONT_TITLE, 15, C.ivory)
    row.title:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 10, 1)
    row.title:SetJustifyH("LEFT")
    row.sub = UI.Text(row, UI.FONT_SMALL, 12, C.muted)
    row.sub:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 10, 0)
    row.sub:SetJustifyH("LEFT")
    row.buttons = {}
    for i = 1, 2 do
        local button = UI.Button(row, 62, 22, "")
        button:SetPoint("RIGHT", -(i - 1) * 68, 0)
        button.run = false
        button:SetScript("OnClick", function(self)
            if self.run then self.run() end
        end)
        row.buttons[i] = button
    end
    row:SetScript("OnEnter", ShowTooltip)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return row
end

-- Lay the lines out under the window's heading, top to bottom, and make the window as
-- tall as they need. A line is { head = text }, { note = text } or
-- { link = item, sub = detail, actions = { { label, fn }, ... } } (first action rightmost).
local function Render(f, lines)
    local y, rows, texts = 62, 0, 0
    for _, line in ipairs(lines) do
        if line.link then
            rows = rows + 1
            local row = f.rows[rows]
            if not row then
                row = MakeRow(f)
                f.rows[rows] = row
            end
            local actions = line.actions or {}
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", f, "TOPLEFT", MARGIN, -y)
            row.link = line.link
            row.icon:SetTexture(UI.ItemIcon(line.link))
            row.title:SetText(UI.ItemText(line.link))
            row.sub:SetText(line.sub or "")
            -- The texts get the room the buttons leave; the game cuts what does not fit.
            local room = f.inner - 38 - #actions * 68
            row.title:SetWidth(room)
            row.sub:SetWidth(room)
            for i, button in ipairs(row.buttons) do
                local action = actions[i]
                button:SetShown(action ~= nil)
                button.label:SetText(action and action[1] or "")
                button.run = action and action[2] or false
            end
            row:Show()
            y = y + ROW_H
        else
            texts = texts + 1
            local text = f.texts[texts]
            if not text then
                text = UI.Text(f, UI.FONT_CAPS, 12, C.label)
                text:SetJustifyH("LEFT")
                text:SetWidth(f.inner)
                f.texts[texts] = text
            end
            UI.SetFont(text, line.head and UI.FONT_CAPS or UI.FONT_SMALL, line.head and 12 or 13)
            text:SetTextColor(unpack(line.head and C.label or C.muted))
            text:ClearAllPoints()
            text:SetPoint("TOPLEFT", f, "TOPLEFT", MARGIN, -(y + (line.head and 6 or 0)))
            text:SetText(line.head or line.note)
            text:Show()
            y = y + (line.head and 28 or 24)
        end
    end
    for i = rows + 1, #f.rows do f.rows[i]:Hide() end
    for i = texts + 1, #f.texts do f.texts[i]:Hide() end
    f:SetHeight(y + 14)
    return y
end

local function NewList(name, width, title, place)
    -- Panel, title, close button, dragging, Escape and remembering where the player
    -- dragged it come with the shared window. `place` is where it starts out.
    local f = UI.Window(name, width, 120, title, place)
    f.inner, f.rows, f.texts = width - 2 * MARGIN, {}, {}
    f:SetScript("OnHide", function() GameTooltip:Hide() end)
    return f
end

----------------------------------------------------------------------
-- The list beside the trade window
----------------------------------------------------------------------
local STATE = {
    ["in"] = Tint(C.good, "In the trade"),
    moving = "Being put in",
    ready = "In your bags",
    retry = "Did not go in by itself",
    full = Tint(C.bad, "No free trade slot"),
    bound = Tint(C.bad, "Soulbound, cannot be traded"),
    missing = Tint(C.bad, "Not in your bags"),
    wait = "Not in the trade yet",
}

local UpdatePopup

local function UpdateSoon()
    C_Timer.After(WAIT + 0.1, function() UpdatePopup() end)
end

-- The Put in button: the same move as the automatic one, but from a click.
local function PutOne(entry)
    if not (trade and trade.open) then return end
    for _, item in ipairs((Survey())) do
        if item.entry == entry and item.state == "ready" then PutIn(item, true) end
    end
    UpdatePopup()
    UpdateSoon()
end

-- Put everything I owe the trade partner into the window.
local function PutAll()
    for _, item in ipairs((Survey())) do
        if item.state == "ready" then
            trade.tried[item.entry] = true
            PutIn(item, false)
        end
    end
end

-- Drop: this one will not be handed over (sold, used, given some other way). It moves to
-- the settled ones, and the list loses the line.
local function DropAction(entry)
    return { "Drop", function() Trade.Settle(entry, "dropped") end }
end

local function PopupLines()
    local gives, gets = Survey()
    local lines, partner = {}, ns.Short(trade.partner)
    if #gives > 0 then lines[#lines + 1] = { head = "You hold for " .. partner } end
    for _, item in ipairs(gives) do
        local entry, state = item.entry, item.state
        local line = { link = entry.link, sub = STATE[state], actions = { DropAction(entry) } }
        if state == "ready" then
            if trade.tried[entry] then line.sub = STATE.retry end
            table.insert(line.actions, 1, { "Put in", function() PutOne(entry) end })
        end
        lines[#lines + 1] = line
    end
    -- What they owe me is only a reminder: it is theirs to put in.
    if #gets > 0 then lines[#lines + 1] = { head = partner .. " holds for you" } end
    for _, item in ipairs(gets) do
        lines[#lines + 1] = { link = item.entry.link, sub = STATE[item.state], actions = { DropAction(item.entry) } }
    end
    return lines
end

UpdatePopup = function()
    local lines = {}
    if trade and trade.open and trade.partner and not trade.dismissed and ns.db then lines = PopupLines() end
    if #lines == 0 then
        if popup then popup:Hide() end
        return
    end
    if not popup then
        -- It starts out beside the game's trade window.
        popup = NewList("FFALootWheelTradePopup", 420, "Hand-over", function(self)
            if TradeFrame then
                self:SetPoint("TOPLEFT", TradeFrame, "TOPRIGHT", 12, 0)
            else
                self:SetPoint("LEFT", UIParent, "CENTER", 220, 60)
            end
        end)
        -- Closed by hand, it stays away for the rest of this trade.
        popup.close:SetScript("OnClick", function()
            if trade then trade.dismissed = true end
            popup:Hide()
        end)
    end
    if not popup:IsShown() then
        -- Beside the trade window again (it may have moved), unless the player has
        -- dragged the list somewhere of their own.
        UI.PlaceWindow(popup)
        popup:Show()
    end
    Render(popup, lines)
end

----------------------------------------------------------------------
-- A trade from opening to closing
----------------------------------------------------------------------
ns.On("TRADE_SHOW", function()
    trade = nil
    if not ns.IsEnabled() or not ns.db then return end
    trade = { open = true, partner = Partner(), claimed = {}, busy = {}, tried = {} }
    ns.Log("trade opened with " .. tostring(trade.partner))
    if not trade.partner then return end
    if ns.db.tradeAuto ~= false then PutAll() end
    UpdatePopup()
    -- The game shows a dropped item a moment later; look again in case it says nothing.
    UpdateSoon()
end)

for _, event in ipairs({ "TRADE_PLAYER_ITEM_CHANGED", "TRADE_TARGET_ITEM_CHANGED", "TRADE_UPDATE" }) do
    ns.On(event, function() UpdatePopup() end)
end

-- A side accepted: this is what will change hands if the trade goes through. The bag
-- counts are kept beside it for the check that stands in for a missing message.
ns.On("TRADE_ACCEPT_UPDATE", function(me, them)
    if not (trade and trade.open and trade.partner) or not (Yes(me) or Yes(them)) then return end
    local deal = { mine = Side(GetTradePlayerItemLink, GetTradePlayerItemInfo), theirs = Side(GetTradeTargetItemLink, GetTradeTargetItemInfo), had = {} }
    local bags = Bags()
    for key in pairs(deal.mine) do deal.had[key] = Count(bags[key]) end
    for key in pairs(deal.theirs) do deal.had[key] = Count(bags[key]) end
    trade.agreed = deal
end)

-- The trade `t` went through: settle the hand-overs whose items were in it. With
-- `checkBags` only those that the bags show to have really come or gone.
local function Complete(t, checkBags)
    local deal = t.agreed
    if t.settled or not deal or not ns.db then return end
    t.settled = true
    local bags = checkBags and Bags()
    local function tick(kind, counts)
        for key, n in pairs(counts) do
            if bags then
                local change = Count(bags[key]) - (deal.had[key] or 0)
                n = math.min(n, kind == "give" and -change or change)
            end
            for _, entry in ipairs(Pending(kind, t.partner)) do
                if n < 1 then break end
                if entry.key == key then
                    n = n - 1
                    ns.Print(kind == "give" and ("Handed " .. entry.link .. " to " .. ns.Colored(entry.who) .. ".") or
                        ("Received " .. entry.link .. " from " .. ns.Colored(entry.who) .. "."))
                    Trade.Settle(entry, "trade")
                end
            end
        end
    end
    tick("give", deal.mine)
    tick("get", deal.theirs)
end

-- Is this message the game's sentence `text`? The number is checked too, in case the
-- sentence itself is worded differently here.
local function Says(kind, message, text, id)
    if text and not ns.IsSecret(message) and message == text then return true end
    return Number(kind) ~= nil and Try(GetGameMessageInfo, kind) == id
end

ns.On("UI_INFO_MESSAGE", function(kind, message)
    if trade and trade.partner and Says(kind, message, ERR_TRADE_COMPLETE, "ERR_TRADE_COMPLETE") then
        Complete(trade, false)
    end
end)

-- Closing says nothing about how the trade ended: accepted and cancelled close alike.
ns.On("TRADE_CLOSED", function()
    if popup then popup:Hide() end
    if not trade or not trade.open then return end -- the game sends this twice
    trade.open = false
    local closed = trade
    C_Timer.After(2, function() Complete(closed, true) end)
end)

----------------------------------------------------------------------
-- /ffa trade: the ledger window
----------------------------------------------------------------------
local function WindowLines()
    local bags, lines = Bags(), {}
    local function section(head, entries, limit, empty, describe)
        lines[#lines + 1] = { head = head }
        if #entries == 0 then lines[#lines + 1] = { note = empty } end
        for i = 1, math.min(#entries, limit) do lines[#lines + 1] = describe(entries[i]) end
        if #entries > limit then lines[#lines + 1] = { note = "and " .. (#entries - limit) .. " more" } end
    end
    -- By hand: Done for an item given some other way, Drop for one that will not be handed over.
    local function actions(entry)
        return { DropAction(entry), { "Done", function() Trade.Settle(entry, "hand") end } }
    end
    section("You hold for others", Pending("give"), 6, "Nothing. An item you loot that someone else wins is listed here.", function(entry)
        return { link = entry.link, sub = "for " .. UI.PlayerText(entry.who) .. "  ·  " .. BagState(bags[entry.key]), actions = actions(entry) }
    end)
    section("Others hold for you", Pending("get"), 4, "Nothing. An item you win that someone else looted is listed here.", function(entry)
        return { link = entry.link, sub = UI.PlayerText(entry.who) .. " has it", actions = actions(entry) }
    end)
    local settled = {}
    for _, entry in ipairs(ns.db.trades) do
        if entry.done then settled[#settled + 1] = entry end
    end
    table.sort(settled, function(a, b) return (a.doneAt or 0) > (b.doneAt or 0) end)
    section("Settled", settled, 4, "Nothing yet.", function(entry)
        return { link = entry.link, sub = (entry.kind == "give" and "to " or "from ") .. UI.PlayerText(entry.who) ..
            "  ·  " .. (HOW[entry.done] or "done") .. "  ·  " .. date("%d %b %H:%M", entry.doneAt or entry.t) }
    end)
    return lines
end

-- Clear all: drop every open hand-over at once. The first click only asks; a second one
-- within CONFIRM seconds does it.
local CONFIRM = 4
local confirmAt -- when Clear all last asked

local function ClearLabel()
    local asking = confirmAt and GetTime() - confirmAt < CONFIRM
    window.clear.label:SetText(asking and "Sure?" or "Clear all")
end

local function ClearAll()
    if not (confirmAt and GetTime() - confirmAt < CONFIRM) then
        local asked = GetTime()
        confirmAt = asked
        ClearLabel()
        C_Timer.After(CONFIRM, function()
            if confirmAt == asked then
                confirmAt = nil
                ClearLabel()
            end
        end)
        return
    end
    confirmAt = nil
    local now, n = time(), 0
    for _, entry in ipairs(ns.db.trades) do
        if not entry.done then
            entry.done, entry.doneAt = "dropped", now
            n = n + 1
        end
    end
    ns.Log("hand-overs cleared: " .. n)
    ns.Print("Cleared " .. (n == 1 and "1 open hand-over." or (n .. " open hand-overs.")))
    Changed()
end

local function RenderWindow()
    local y = Render(window, WindowLines())
    local open = #Pending("give") + #Pending("get") > 0
    window.clear:SetShown(open)
    if open then
        window.clear:ClearAllPoints()
        window.clear:SetPoint("TOPRIGHT", window, "TOPRIGHT", -MARGIN, -(y + 4))
        window:SetHeight(y + 44)
    end
    ClearLabel()
end

Changed = function()
    if window and window:IsShown() and ns.db then RenderWindow() end
    UpdatePopup()
end

function Trade.Show()
    if not ns.db then return end
    if not window then
        -- Hung from its top edge, so that it grows downwards when the lists get longer.
        window = NewList("FFALootWheelTradeFrame", 440, "Hand-overs", function(self)
            self:SetPoint("TOP", UIParent, "CENTER", 0, 300)
        end)
        window.clear = UI.Button(window, 96, 22, "Clear all")
        window.clear:SetScript("OnClick", ClearAll)
    end
    confirmAt = nil
    window:Show()
    RenderWindow()
end

function Trade.Hide()
    if window then window:Hide() end
end

function Trade.Toggle()
    if window and window:IsShown() then Trade.Hide() else Trade.Show() end
end

-- Whether an item is in the bags is part of both lists.
ns.On("BAG_UPDATE_DELAYED", function() Changed() end)
ns.Listen("ROSTER", function() Changed() end)

ns.On("PLAYER_LOGIN", function()
    local db = ns.db
    if type(db.trades) ~= "table" then db.trades = {} end
    -- A hand-over still open a day after the roll will not happen any more: the group has
    -- broken up. It is closed as "expired" and stays in the Settled list.
    local now, expired = time(), 0
    for _, entry in ipairs(db.trades) do
        if not entry.done and now - (entry.t or 0) > EXPIRE then
            entry.done, entry.doneAt = "expired", now
            expired = expired + 1
        end
    end
    if expired > 0 then
        ns.Log("hand-overs expired: " .. expired)
        ns.Print((expired == 1 and "1 hand-over" or (expired .. " hand-overs")) .. " older than a day " ..
            (expired == 1 and "was" or "were") .. " taken off the list.")
    end
    local held = #Pending("give")
    if held > 0 and ns.IsEnabled() then
        ns.Print("You are still holding " .. (held == 1 and "1 item" or (held .. " items")) .. " for other players. /ffa trade lists them.")
    end
end)

ns.Command("trade", function(rest)
    local word, arg = (rest or ""):lower():match("^(%S*)%s*(.-)$")
    if word == "auto" then
        if arg == "on" or arg == "off" then ns.db.tradeAuto = (arg == "on") end
        ns.Print("Items you hold for a player are put into a trade with them " ..
            (ns.db.tradeAuto ~= false and "by themselves." or "when you click Put in.") .. " (/ffa trade auto on|off)")
    else
        Trade.Toggle()
    end
end, "/ffa trade - what you hold for others, what others hold for you, and what was handed over; /ffa trade auto on|off - put items into the trade window without a click")
