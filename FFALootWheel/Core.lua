-- FFA Loot Wheel: core. Shared helpers, group roster, Free For All detection, slash commands.
local ADDON, ns = ...

ns.VERSION = "1.4.0"
ns.PREFIX = "FFALW"
ns.active = false -- true while we are in a group that uses Free For All
ns.roster = { list = {}, info = {}, alias = {} }

local QUALITY_NAMES = { [2] = "Uncommon", [3] = "Rare", [4] = "Epic", [5] = "Legendary" }
local MODE_NAMES = { wheel = "Wheel (random)", even = "Even shares (fewest items wins)" }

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
-- The addon's own notices, for its parts to tell each other what happened
----------------------------------------------------------------------
--   STATE                              the addon was switched on or off, or went active or inactive
--   ROSTER                             the group was read again
--   WIN     entry, spin                a roll finished (not a demo); `entry` is its history record
--   PICKUP  looter, link, itemKey      someone in the group picked up an uncommon or better item
--   HOLDER  entry                      a recorded win's item was picked up later; entry.holder is now set
--   HISTORY                            the history was added to or cleared
--   BLACKLIST                          an item was put on or taken off the blacklist
local listeners = {}

function ns.Listen(notice, fn)
    listeners[notice] = listeners[notice] or {}
    table.insert(listeners[notice], fn)
end

function ns.Fire(notice, ...)
    local list = listeners[notice]
    if not list then return end
    for i = 1, #list do
        -- One part failing must not stop a roll or the other parts.
        local ok, err = pcall(list[i], ...)
        if not ok then
            ns.Log("error in " .. notice .. ": " .. tostring(err))
            if geterrorhandler then geterrorhandler()(err) end
        end
    end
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
    return nil -- said outright: tostring(ns.LeaderName()) fails on a function that returns nothing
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

-- The player's own switch (the minimap button, /ffa on and /ffa off). Off means the
-- addon does nothing at all, even in a Free For All group.
function ns.IsEnabled()
    return not ns.db or ns.db.enabled ~= false
end

-- A party session runs from joining a group until leaving it, and survives a reload.
-- Every win is stamped with its session, so the history can show "this run".
local function TrackSession()
    local db = ns.db
    if not db then return end
    local session = db.session
    local grouped = IsInGroup() and true or false
    if grouped and not session.open then
        session.id, session.started, session.open = session.id + 1, time(), true
    elseif not grouped and session.open then
        session.open = false
    end
end

function ns.SessionId()
    return ns.db and ns.db.session.id or 0
end

function ns.Refresh()
    BuildRoster()
    TrackSession()
    local ffa = IsInGroup() and IsFFA() and true or false
    local active = ffa and ns.IsEnabled()
    if active ~= ns.active then
        ns.active = active
        ns.Log("active=" .. tostring(active) .. " enabled=" .. tostring(ns.IsEnabled()) .. " lootMethod=" .. tostring(ns.RawLootMethod()) ..
            " group=" .. #ns.roster.list .. " leader=" .. tostring(ns.LeaderName()) .. " me=" .. tostring(ns.PlayerFull()))
        if active then
            local leader = ns.LeaderName()
            ns.Print("Free For All detected - the wheel is |cff40ff40active|r. " ..
                (ns.IsLeader() and "You are the leader, so you own the rolls." or
                ("Roll owner: " .. (leader and ns.Colored(leader) or "unknown") .. ".")))
            ns.Print("Group (" .. #ns.roster.list .. "): " .. ns.GroupSummary())
            if ns.OnActivated then ns.OnActivated() end
        elseif ffa then
            ns.Print("Switched |cffff4040off|r - nothing is rolled or shown until you switch it back on (/ffa on).")
        else
            ns.Print("Free For All is off - the wheel is |cffff4040inactive|r.")
        end
        ns.Fire("STATE")
    end
    ns.Fire("ROSTER")
end

function ns.SetEnabled(on)
    on = on and true or false
    if ns.IsEnabled() == on then return end
    ns.db.enabled = on
    ns.Log("enabled=" .. tostring(on))
    local before = ns.active
    ns.Refresh()
    if before == ns.active then
        -- Not in a Free For All group: nothing else announced the change.
        ns.Print(on and "Switched |cff40ff40on|r. It starts by itself in a Free For All group."
            or "Switched |cffff4040off|r. It stays off, even in a Free For All group.")
        ns.Fire("STATE")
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
    if db.enabled == nil then db.enabled = true end
    if db.rollMode ~= "even" then db.rollMode = "wheel" end -- "wheel": random; "even": fewest wins gets it
    db.session = db.session or { id = 0, started = 0, open = false }
    db.history = db.history or {}
    db.blacklist = db.blacklist or {} -- item id -> item link: never rolled
    -- Carry on the saved log, so a reload does not lose what happened before it.
    local log = db.debug or {}
    for _, line in ipairs(ns.debugLog) do log[#log + 1] = line end
    ns.debugLog, db.debug = log, log
    ns.Log("login v" .. ns.VERSION)
    ns.db = db
    QueueRefresh()
end)

-- Record a win. `holder` is who picked the item up, when that is known; `id` is the
-- roll's id, the same on every client. Returns the record.
function ns.AddHistory(winner, link, holder, id)
    local history = ns.db.history
    local entry = { t = time(), winner = winner, link = link, holder = holder, id = id, session = ns.SessionId() }
    history[#history + 1] = entry
    while #history > 500 do table.remove(history, 1) end
    ns.Fire("HISTORY")
    return entry
end

-- The wins of the party session in progress (or of the last one, when not in a group).
function ns.SessionHistory()
    local wins, session = {}, ns.SessionId()
    for _, entry in ipairs(ns.db.history) do
        if entry.session == session then wins[#wins + 1] = entry end
    end
    return wins
end

function ns.PrintHistory(count)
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
-- Each part of the addon adds its own commands with ns.Command(name, fn, help).
-- `fn` gets the text after the command. A later ns.Command for the same name replaces
-- the earlier one (History.lua replaces the plain-text "history" below with its window).
local commands, helpOrder = {}, {}

function ns.Command(name, fn, help)
    if not commands[name] then helpOrder[#helpOrder + 1] = name end
    commands[name] = { fn = fn, help = help }
end

ns.Command("on", function() ns.SetEnabled(true) end, "/ffa on | off | toggle - switch the addon on or off for yourself")
ns.Command("off", function() ns.SetEnabled(false) end)
ns.Command("toggle", function() ns.SetEnabled(not ns.IsEnabled()) end)

ns.Command("status", function()
    ns.Refresh()
    local state = "|cffff4040inactive|r (needs a group on Free For All)"
    if ns.active then
        state = "|cff40ff40active|r"
    elseif not ns.IsEnabled() then
        state = "|cffff4040switched off|r (/ffa on switches it back on)"
    end
    ns.Print("Wheel is " .. state .. ".")
    local leader = ns.LeaderName()
    if IsInGroup() then
        ns.Print("Roll owner: " .. (leader and ns.Colored(leader) or "unknown") ..
            ". Rolling " .. (QUALITY_NAMES[ns.db.minQuality] or "?") .. " and better (leader's setting applies).")
        ns.Print("Your roll mode: " .. MODE_NAMES[ns.RollMode()] .. (ns.IsLeader() and "." or " (used while you lead)."))
        ns.Print("Group (" .. #ns.roster.list .. "): " .. ns.GroupSummary())
    end
end, "/ffa status - is the wheel active, who leads, who is in the group")

ns.Command("who", function() ns.WhoHasAddon() end, "/ffa who - which group members have the addon")
ns.Command("spin", function(rest) ns.ManualSpin(rest) end, "/ffa spin [item link] - leader: spin the wheel for an item by hand")

ns.Command("quality", function(rest)
    local q = tonumber(rest)
    if q and QUALITY_NAMES[q] then
        ns.db.minQuality = q
        ns.Print("Rolling " .. QUALITY_NAMES[q] .. " and better when you are the leader.")
    else
        ns.Print("Use /ffa quality 2, 3, 4 or 5. Current: " .. ns.db.minQuality .. " (" .. (QUALITY_NAMES[ns.db.minQuality] or "?") .. ").")
    end
end, "/ffa quality 2-5 - leader: lowest quality that is rolled (2 green, 3 blue, 4 epic)")

----------------------------------------------------------------------
-- Roll mode: the random wheel, or even shares (whoever has won the fewest
-- items this session gets the next one). The leader's setting decides.
----------------------------------------------------------------------

function ns.RollMode()
    return ns.db and ns.db.rollMode == "even" and "even" or "wheel"
end

function ns.SetRollMode(mode)
    if mode ~= "even" and mode ~= "wheel" then return end
    ns.db.rollMode = mode
    local note = ""
    if IsInGroup() and not ns.IsLeader() then note = " (The leader's own mode decides while you are not leading.)" end
    ns.Print("Roll mode: " .. MODE_NAMES[mode] .. "." .. note)
    ns.Fire("ROLL_MODE")
end

ns.Command("mode", function(rest)
    if rest == "even" or rest == "wheel" then
        ns.SetRollMode(rest)
    elseif rest == "toggle" then
        ns.SetRollMode(ns.RollMode() == "even" and "wheel" or "even")
    else
        ns.Print("Roll mode: " .. MODE_NAMES[ns.RollMode()] .. ". /ffa mode wheel | even | toggle changes it.")
    end
end, "/ffa mode wheel|even|toggle - leader: random wheel, or even shares (fewest items this session gets the next)")

ns.Command("materials", function(rest)
    if rest == "on" or rest == "off" then ns.db.rollMaterials = (rest == "on") end
    ns.Print("Crafting materials are " .. (ns.db.rollMaterials and "rolled" or "not rolled") .. " when you are the leader.")
end, "/ffa materials on|off - leader: roll crafting materials too (off by default)")

ns.Command("announce", function(rest)
    if rest == "on" or rest == "off" then ns.db.announce = (rest == "on") end
    ns.Print("Announcing winners in group chat: " .. (ns.db.announce and "on" or "off") .. ".")
end, "/ffa announce on|off - leader: post winners in group chat")

ns.Command("history", function(rest) ns.PrintHistory(tonumber(rest)) end, "/ffa history [n] - show the last wins")

ns.Command("clear", function()
    ns.db.history = {}
    ns.Print("History cleared.")
    ns.Fire("HISTORY")
end, "/ffa clear - wipe the win history")

ns.Command("test", function() ns.TestSpin() end, "/ffa test - spin a demo wheel only you can see")
ns.Command("show", function() ns.Wheel.Show() end, "/ffa show | hide - open or close the wheel window")
ns.Command("hide", function() ns.Wheel.Hide() end)
ns.Command("debug", function(rest) PrintDebug(tonumber(rest)) end, "/ffa debug [n] - what the addon saw and decided, for when a drop did not roll")

local function Help()
    ns.Print("v" .. ns.VERSION .. " commands:")
    for _, name in ipairs(helpOrder) do
        if commands[name].help then ns.Print("  " .. commands[name].help) end
    end
end

SLASH_FFALOOTWHEEL1 = "/ffa"
SLASH_FFALOOTWHEEL2 = "/ffawheel"
SlashCmdList["FFALOOTWHEEL"] = function(input)
    input = input or ""
    local cmd, rest = input:match("^%s*(%S*)%s*(.-)%s*$")
    local command = commands[(cmd or ""):lower()]
    if command then
        command.fn(rest or "")
    else
        Help()
    end
end
