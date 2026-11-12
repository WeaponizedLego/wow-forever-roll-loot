-- FFA Loot Wheel: core. Shared helpers, group roster, Free For All detection, slash commands.
local ADDON, ns = ...

ns.VERSION = "1.0.0"
ns.PREFIX = "FFALW"
ns.active = false -- true while we are in a group that uses Free For All
ns.roster = { list = {}, info = {}, alias = {} }

local QUALITY_NAMES = { [2] = "Uncommon", [3] = "Rare", [4] = "Epic", [5] = "Legendary" }

-- Forever hides some values from addons in combat ("secret values"). Never touch those.
local issecret = issecretvalue or function() return false end
ns.IsSecret = issecret

function ns.Print(msg)
    local frame = DEFAULT_CHAT_FRAME
    if frame then frame:AddMessage("|cffffd100FFA Wheel:|r " .. tostring(msg)) end
end

-- A short log of what the addon saw and decided. It is kept in the saved settings,
-- so it can be read from the SavedVariables file after a reload. /ffa debug prints it.
ns.debugLog = {}
function ns.Log(text)
    local log = ns.debugLog
    log[#log + 1] = date("%H:%M:%S") .. " " .. tostring(text)
    while #log > 300 do table.remove(log, 1) end
end

----------------------------------------------------------------------
-- Events
----------------------------------------------------------------------
local handlers = {}
local eventFrame = CreateFrame("Frame")
eventFrame:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    if not list then return end
    for i = 1, #list do list[i](...) end
end)

function ns.On(event, fn)
    if not handlers[event] then
        -- An event name the client does not know raises an error; skip it quietly.
        if not pcall(eventFrame.RegisterEvent, eventFrame, event) then return end
        handlers[event] = {}
    end
    table.insert(handlers[event], fn)
end

----------------------------------------------------------------------
-- Names
----------------------------------------------------------------------
local function MyRealm()
    local realm = GetNormalizedRealmName and GetNormalizedRealmName()
    if not realm or realm == "" then
        realm = (GetRealmName and GetRealmName() or ""):gsub("[%s%-]", "")
    end
    return realm
end

-- "Name-Realm" for a unit, or nil when the name is unknown or hidden.
function ns.FullName(unit)
    local name, realm = UnitName(unit)
    if not name or issecret(name) or name == "" or name == UNKNOWNOBJECT then return nil end
    if not realm or issecret(realm) or realm == "" then realm = MyRealm() end
    return name .. "-" .. realm
end

function ns.PlayerFull()
    return ns.FullName("player")
end

-- Forever gives characters a surname where other clients have a realm, and shows it
-- with a space ("Mel Durian").
local HAS_SURNAMES = C_NameUtil and C_NameUtil.ReplaceSurnameSeparatorWithLinkSeparator and true or false

-- The game writes a player's name in several ways depending on where it appears
-- (chat lines, addon message senders, unit functions). Turn any of them into the
-- roster's "Name-Second" form, or nil when it is nobody in the group.
function ns.Resolve(name)
    if not name or issecret(name) or name == "" then return nil end
    local alias = ns.roster.alias
    local found = alias[name]
    if found then return found end
    -- Cut trailing "-Something" parts (a realm added after the surname) one at a time.
    local cut = name
    while true do
        local shorter = cut:match("^(.+)%-[^%-]+$")
        if not shorter then return nil end
        found = alias[shorter]
        if found then return found end
        cut = shorter
    end
end

-- Name for display: drop the realm when it is our own.
function ns.Short(full)
    if not full then return "?" end
    local name, second = full:match("^(.-)%-(.+)$")
    if not name then return full end
    if second == MyRealm() then return name end
    if HAS_SURNAMES then return name .. " " .. second end
    return full
end

function ns.ClassColor(full)
    local info = ns.roster.info[full]
    local color = info and info.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[info.class]
    if color then return color.r, color.g, color.b end
    return 1, 1, 1
end

function ns.Colored(full)
    local r, g, b = ns.ClassColor(full)
    return string.format("|cff%02x%02x%02x%s|r", math.floor(r * 255), math.floor(g * 255), math.floor(b * 255), ns.Short(full))
end

----------------------------------------------------------------------
-- Group roster and Free For All detection
----------------------------------------------------------------------
-- The loot method as the client reports it: an Enum.LootMethod number on modern
-- clients, a word ("freeforall") on older ones.
function ns.RawLootMethod()
    local get = (C_PartyInfo and C_PartyInfo.GetLootMethod) or GetLootMethod
    if not get then return nil end
    local ok, method = pcall(get)
    if not ok or issecret(method) then return nil end
    return method
end

local function IsFFA()
    local method = ns.RawLootMethod()
    if type(method) == "string" then return method:lower() == "freeforall" end
    local ffa = Enum and Enum.LootMethod and Enum.LootMethod.Freeforall or 0
    return method == ffa
end

function ns.IsLeader()
    return IsInGroup() and UnitIsGroupLeader("player") and true or false
end

function ns.LeaderName()
    for full, info in pairs(ns.roster.info) do
        if info.leader then return full end
    end
end

local function BuildRoster()
    local list, info, alias = {}, {}, {}
    -- Two members can share a first name; such a spelling then points at nobody.
    local function known(spelling, full)
        if alias[spelling] == nil or alias[spelling] == full then
            alias[spelling] = full
        else
            alias[spelling] = false
        end
    end
    local function add(unit)
        if not UnitExists(unit) then return end
        local full = ns.FullName(unit)
        if not full or info[full] then return end
        local name, second = full:match("^(.-)%-(.+)$")
        known(full, full)
        known(name .. " " .. second, full)
        known(name .. "-" .. MyRealm(), full)
        known(name, full)
        local _, class = UnitClass(unit)
        info[full] = {
            unit = unit,
            class = (class and not issecret(class)) and class or nil,
            online = UnitIsConnected(unit) and true or false,
            leader = UnitIsGroupLeader(unit) and true or false,
        }
        list[#list + 1] = full
    end
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do add("raid" .. i) end
    elseif IsInGroup() then
        add("player")
        for i = 1, GetNumGroupMembers() - 1 do add("party" .. i) end
    else
        add("player")
    end
    table.sort(list)
    ns.roster.list, ns.roster.info, ns.roster.alias = list, info, alias
end

-- Everyone who takes part in a roll: all group members that are online.
function ns.EligibleNames()
    local names = {}
    for _, full in ipairs(ns.roster.list) do
        if ns.roster.info[full].online then names[#names + 1] = full end
    end
    return names
end

function ns.GroupSummary()
    local parts = {}
    for _, full in ipairs(ns.roster.list) do
        local text = ns.Colored(full)
        if ns.roster.info[full].leader then text = text .. " (leader)" end
        if not ns.roster.info[full].online then text = text .. " (offline)" end
        parts[#parts + 1] = text
    end
    return table.concat(parts, ", ")
end

function ns.Refresh()
    BuildRoster()
    local active = IsInGroup() and IsFFA() and true or false
    if active ~= ns.active then
        ns.active = active
        ns.Log("active=" .. tostring(active) .. " lootMethod=" .. tostring(ns.RawLootMethod()) ..
            " group=" .. #ns.roster.list .. " leader=" .. tostring(ns.LeaderName()) .. " me=" .. tostring(ns.PlayerFull()))
        if active then
            local leader = ns.LeaderName()
            ns.Print("Free For All detected - the wheel is |cff40ff40active|r. " ..
                (ns.IsLeader() and "You are the leader, so you own the rolls." or
                ("Roll owner: " .. (leader and ns.Colored(leader) or "unknown") .. ".")))
            ns.Print("Group (" .. #ns.roster.list .. "): " .. ns.GroupSummary())
            if ns.OnActivated then ns.OnActivated() end
        else
            ns.Print("Free For All is off - the wheel is |cffff4040inactive|r.")
        end
    end
end

-- Roster events arrive in bursts; refresh once shortly after the last one.
local refreshQueued = false
local function QueueRefresh()
    if refreshQueued then return end
    refreshQueued = true
    C_Timer.After(0.5, function()
        refreshQueued = false
        ns.Refresh()
    end)
end

for _, event in ipairs({
    "GROUP_ROSTER_UPDATE", "PARTY_LOOT_METHOD_CHANGED", "PARTY_LEADER_CHANGED",
    "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "UNIT_CONNECTION",
}) do
    ns.On(event, QueueRefresh)
end

----------------------------------------------------------------------
-- Saved settings and win history
----------------------------------------------------------------------
ns.On("PLAYER_LOGIN", function()
    FFALootWheelDB = FFALootWheelDB or {}
    local db = FFALootWheelDB
    if db.minQuality == nil then db.minQuality = 2 end
    if db.announce == nil then db.announce = true end
    if db.rollMaterials == nil then db.rollMaterials = false end
    db.history = db.history or {}
    -- Carry on the saved log, so a reload does not lose what happened before it.
    local log = db.debug or {}
    for _, line in ipairs(ns.debugLog) do log[#log + 1] = line end
    ns.debugLog, db.debug = log, log
    ns.Log("login v" .. ns.VERSION)
    ns.db = db
    QueueRefresh()
end)

function ns.AddHistory(winner, link)
    local history = ns.db.history
    history[#history + 1] = { t = time(), winner = winner, link = link }
    while #history > 300 do table.remove(history, 1) end
end

local function PrintHistory(count)
    local history = ns.db.history
    if #history == 0 then
        ns.Print("No wins recorded yet.")
        return
    end
    count = math.min(count or 15, #history)
    ns.Print("Last " .. count .. " wins:")
    local wins = {}
    for i = #history - count + 1, #history do
        local entry = history[i]
        ns.Print("  " .. date("%d %b %H:%M", entry.t) .. "  " .. ns.Colored(entry.winner) .. "  " .. entry.link)
        wins[entry.winner] = (wins[entry.winner] or 0) + 1
    end
    local parts = {}
    for full, n in pairs(wins) do parts[#parts + 1] = ns.Short(full) .. " " .. n end
    table.sort(parts)
    ns.Print("Tally: " .. table.concat(parts, ", "))
end

local function PrintDebug(count)
    ns.Refresh()
    ns.Print("v" .. ns.VERSION .. "  active: " .. tostring(ns.active) .. "  in group: " .. tostring(IsInGroup() and true or false) ..
        "  loot method: " .. tostring(ns.RawLootMethod()) .. " (Free For All is " ..
        tostring(Enum and Enum.LootMethod and Enum.LootMethod.Freeforall or "0/freeforall") .. ")")
    ns.Print("me: " .. tostring(ns.PlayerFull()) .. "  leader: " .. tostring(ns.LeaderName()) ..
        "  I lead: " .. tostring(ns.IsLeader()) .. "  rolling quality " .. tostring(ns.db.minQuality) .. "+")
    ns.Print("roster: " .. table.concat(ns.roster.list, ", "))
    local log = ns.debugLog
    count = math.min(count or 20, #log)
    ns.Print("last " .. count .. " log lines (all of them are saved on /reload):")
    for i = #log - count + 1, #log do ns.Print("  " .. log[i]) end
end

----------------------------------------------------------------------
-- Slash commands
----------------------------------------------------------------------
local function Help()
    ns.Print("v" .. ns.VERSION .. " commands:")
    ns.Print("  /ffa status - is the wheel active, who leads, who is in the group")
    ns.Print("  /ffa who - which group members have the addon")
    ns.Print("  /ffa spin [item link] - leader: spin the wheel for an item by hand")
    ns.Print("  /ffa quality 2-5 - leader: lowest quality that is rolled (2 green, 3 blue, 4 epic)")
    ns.Print("  /ffa materials on|off - leader: roll crafting materials too (off by default)")
    ns.Print("  /ffa announce on|off - leader: post winners in group chat")
    ns.Print("  /ffa history [n] - show the last wins;  /ffa clear - wipe them")
    ns.Print("  /ffa test - spin a demo wheel only you can see;  /ffa show | hide")
    ns.Print("  /ffa debug [n] - what the addon saw and decided, for when a drop did not roll")
end

SLASH_FFALOOTWHEEL1 = "/ffa"
SLASH_FFALOOTWHEEL2 = "/ffawheel"
SlashCmdList["FFALOOTWHEEL"] = function(input)
    input = input or ""
    local cmd, rest = input:match("^%s*(%S*)%s*(.-)%s*$")
    cmd = (cmd or ""):lower()
    if cmd == "status" then
        ns.Refresh()
        ns.Print("Wheel is " .. (ns.active and "|cff40ff40active|r" or "|cffff4040inactive|r (needs a group on Free For All)") .. ".")
        local leader = ns.LeaderName()
        if IsInGroup() then
            ns.Print("Roll owner: " .. (leader and ns.Colored(leader) or "unknown") ..
                ". Rolling " .. (QUALITY_NAMES[ns.db.minQuality] or "?") .. " and better (leader's setting applies).")
            ns.Print("Group (" .. #ns.roster.list .. "): " .. ns.GroupSummary())
        end
    elseif cmd == "who" then
        ns.WhoHasAddon()
    elseif cmd == "spin" then
        ns.ManualSpin(rest)
    elseif cmd == "quality" then
        local q = tonumber(rest)
        if q and QUALITY_NAMES[q] then
            ns.db.minQuality = q
            ns.Print("Rolling " .. QUALITY_NAMES[q] .. " and better when you are the leader.")
        else
            ns.Print("Use /ffa quality 2, 3, 4 or 5. Current: " .. ns.db.minQuality .. " (" .. (QUALITY_NAMES[ns.db.minQuality] or "?") .. ").")
        end
    elseif cmd == "announce" then
        if rest == "on" or rest == "off" then ns.db.announce = (rest == "on") end
        ns.Print("Announcing winners in group chat: " .. (ns.db.announce and "on" or "off") .. ".")
    elseif cmd == "materials" then
        if rest == "on" or rest == "off" then ns.db.rollMaterials = (rest == "on") end
        ns.Print("Crafting materials are " .. (ns.db.rollMaterials and "rolled" or "not rolled") .. " when you are the leader.")
    elseif cmd == "history" then
        PrintHistory(tonumber(rest))
    elseif cmd == "clear" then
        ns.db.history = {}
        ns.Print("History cleared.")
    elseif cmd == "debug" then
        PrintDebug(tonumber(rest))
    elseif cmd == "test" then
        ns.TestSpin()
    elseif cmd == "show" then
        ns.Wheel.Show()
    elseif cmd == "hide" then
        ns.Wheel.Hide()
    else
        Help()
    end
end
