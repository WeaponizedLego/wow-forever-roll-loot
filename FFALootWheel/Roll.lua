-- FFA Loot Wheel: spotting loot, and the leader deciding and broadcasting each roll.
--
-- A drop is rolled when someone picks it up, never when it is only seen on a corpse:
-- several players can look at one corpse, but an item is picked up once.
-- The exception is an item that binds on pick-up: whoever loots it could not trade it, so
-- it is rolled as soon as someone with the addon sees it, and the winner loots it. Its
-- later pick-up, and other players' sightings of it, are then not rolled again.
-- The leader hears of a pick-up in one of two ways:
--   1. Chat:   the game's own "X receives loot: [item]" line, which the leader sees for
--              everyone, so a drop is rolled even when the looter does not have the addon.
--   2. Report: a member with the addon tells the leader they picked up something they saw
--              on a creature's corpse, in case the leader is too far away for the chat line.
-- Both can arrive for one pick-up, so the leader pairs them up and rolls it once.
-- The loot window only tells where an item came from: the leader's own pick-ups, and a
-- member's report, count only for items that were seen on a dead creature.
local ADDON, ns = ...

local REMEMBER = 30 * 60 -- seconds a pick-up is remembered, to say who holds an item
local SEEN_FOR = 5 * 60  -- seconds an item seen on a corpse counts as "from a creature"
local PAIR_WINDOW = 20   -- seconds within which a chat line and a report are the same pick-up

-- Addon messages hold 255 bytes. Modern item links can be long, so when one will not
-- fit, cut the bonus data out of it and keep just the item id and name.
local function FitLink(link, room)
    if #link <= room then return link end
    local short = link:gsub("(|Hitem:%d+)[^|]*", "%1", 1)
    if #short <= room then return short end
    return short:match("%[.-%]") or "[item]"
end

-- The same item, however its link is written: item id plus name.
local function ItemKey(link)
    return (link:match("item:(%d+)") or "?") .. ":" .. (link:match("%[(.-)%]") or link)
end

local QUALITY_BY_COLOR = { ["9d9d9d"] = 0, ["ffffff"] = 1, ["1eff00"] = 2, ["0070dd"] = 3, ["a335ee"] = 4, ["ff8000"] = 5 }

local function LinkQuality(link)
    local q = link:match("|cnIQ(%d+):")
    if q then return tonumber(q) end
    local hex = link:match("|c%x%x(%x%x%x%x%x%x)")
    if hex and QUALITY_BY_COLOR[hex:lower()] then return QUALITY_BY_COLOR[hex:lower()] end
    if C_Item and C_Item.GetItemQualityByID then
        local ok, quality = pcall(C_Item.GetItemQualityByID, link)
        if ok and type(quality) == "number" then return quality end
    end
end

-- The item's class as the game files it: 12 quest, 7 trade goods, 5 reagent, ...
local function ItemClass(link)
    local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not instant then return nil end
    local ok, _, _, _, _, _, classID = pcall(instant, link)
    if ok and type(classID) == "number" then return classID end
end

local function IsQuestItem(link)
    return ItemClass(link) == (Enum and Enum.ItemClass and Enum.ItemClass.Questitem or 12)
end

-- Crafting materials: cloth, leather, ore, herbs, raw gems, elemental and enchanting
-- materials, cooking ingredients and the like. Gear, recipes and cut gems are not.
local function IsMaterial(link)
    local classID = ItemClass(link)
    local classes = Enum and Enum.ItemClass
    if classID == (classes and classes.Tradegoods or 7) or classID == (classes and classes.Reagent or 5) then
        return true
    end
    -- The game also flags reagents filed under other classes. This needs the item's
    -- full data, which may not have loaded yet; then the class above decides alone.
    local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if info then
        local results = { pcall(info, link) }
        if results[1] and results[18] == true then return true end -- isCraftingReagent
    end
    return false
end

-- Does this item bind when picked up? Then nobody can trade it after looting it, so it is
-- rolled while still on the corpse. `slot` is its loot window slot, for the tooltip,
-- which knows even when the item's data has not loaded yet.
local function BindsOnPickup(link, slot)
    local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if info then
        local results = { pcall(info, link) }
        local bind = results[1] and results[15] -- bindType: 1 is bind on pick-up
        if type(bind) == "number" and not ns.IsSecret(bind) then return bind == 1 end
    end
    local text = ITEM_BIND_ON_PICKUP
    if slot and type(text) == "string" and C_TooltipInfo and C_TooltipInfo.GetLootItem then
        local ok, data = pcall(C_TooltipInfo.GetLootItem, slot)
        if ok and type(data) == "table" and type(data.lines) == "table" then
            for _, line in ipairs(data.lines) do
                local left = line.leftText
                if type(left) == "string" and not ns.IsSecret(left) and left == text then return true end
            end
        end
    end
    return false
end

----------------------------------------------------------------------
-- The blacklist: items that are never rolled again
----------------------------------------------------------------------
-- Kept by item id, so every way the game writes an item's link is caught. The link
-- itself is kept too, to show the item in the list. The leader's list decides.
local function ItemId(link)
    return tonumber(type(link) == "string" and link:match("item:(%d+)"))
end

function ns.IsBlacklisted(link)
    local id = ItemId(link)
    return id and ns.db and ns.db.blacklist[id] ~= nil or false
end

-- The blacklist as { id, link } pairs, sorted by item name, as /ffa blacklist numbers them.
function ns.BlacklistEntries()
    local list = {}
    for id, link in pairs(ns.db.blacklist) do list[#list + 1] = { id = id, link = link } end
    local function name(e) return (e.link:match("%[(.-)%]") or e.link):lower() end
    table.sort(list, function(a, b)
        if name(a) ~= name(b) then return name(a) < name(b) end
        return a.id < b.id
    end)
    return list
end

local function LeaderNote()
    if ns.IsLeader() or not IsInGroup() then return "" end
    return " (The leader's own blacklist decides what is rolled while you are not leading.)"
end

function ns.AddToBlacklist(link)
    local id = ItemId(link)
    if not id then
        ns.Print("Shift-click an item into the command: /ffa blacklist [item link]")
        return
    end
    if ns.db.blacklist[id] then
        ns.Print(link .. " is already blacklisted.")
        return
    end
    ns.db.blacklist[id] = link
    ns.Log("blacklisted " .. link)
    ns.Print("Blacklisted " .. link .. " - it will not be rolled again. /ffa unblacklist undoes it." .. LeaderNote())
    ns.Fire("BLACKLIST")
end

-- `what` is an item link, an item id, or the number /ffa blacklist shows beside it.
function ns.RemoveFromBlacklist(what)
    local id = ItemId(what)
    if not id then
        local n = tonumber(what)
        local entries = ns.BlacklistEntries()
        if n and entries[n] then
            id = entries[n].id
        elseif n and ns.db.blacklist[n] then
            id = n
        end
    end
    local link = id and ns.db.blacklist[id]
    if not link then
        ns.Print("That item is not on the blacklist. /ffa blacklist lists what is.")
        return
    end
    ns.db.blacklist[id] = nil
    ns.Log("unblacklisted " .. link)
    ns.Print(link .. " is rolled again.")
    ns.Fire("BLACKLIST")
end

function ns.ToggleBlacklist(link)
    if ns.IsBlacklisted(link) then ns.RemoveFromBlacklist(link) else ns.AddToBlacklist(link) end
end

function ns.PrintBlacklist()
    local entries = ns.BlacklistEntries()
    if #entries == 0 then
        ns.Print("The blacklist is empty. /ffa blacklist [item link] adds an item, or right-click it in the history or on the wheel.")
        return
    end
    ns.Print("Never rolled (" .. #entries .. "):")
    for i, e in ipairs(entries) do ns.Print("  " .. i .. ". " .. e.link) end
    ns.Print("/ffa unblacklist [number or item link] rolls one again.")
end

ns.Command("blacklist", function(rest)
    if rest == "" then ns.PrintBlacklist() else ns.AddToBlacklist(rest) end
end, "/ffa blacklist [item link] - leader: never roll this item again; without a link, list the blacklist")
ns.Command("unblacklist", function(rest) ns.RemoveFromBlacklist(rest) end,
    "/ffa unblacklist [number or item link] - take an item off the blacklist")

-- Leader: is this an item the group does not want rolled?
local function Unwanted(link)
    if ns.IsBlacklisted(link) then
        ns.Log("skipped, blacklisted: " .. link)
        return true
    end
    if not ns.db.rollMaterials and IsMaterial(link) then
        ns.Log("skipped, crafting material: " .. link)
        return true
    end
    return false
end

local function Prune(seen, maxAge)
    local now = time()
    for key, t in pairs(seen) do
        if now - (type(t) == "table" and t.t or t) > maxAge then seen[key] = nil end
    end
end

----------------------------------------------------------------------
-- Everyone: remember which items were seen on a creature's corpse, and
-- report bind-on-pick-up ones, which are rolled right away
----------------------------------------------------------------------
local seen = {}     -- item key -> time it was last seen in a loot window, on a creature
local bopSent = {}  -- item key -> { n = copies last reported, t = when }
local OnBopSeen     -- leader: a bind-on-pick-up item on a corpse (defined below)

local function ScanLoot()
    if not ns.active or not GetNumLootItems then return end
    if IsFishingLoot and IsFishingLoot() then return end
    Prune(seen, SEEN_FOR)
    Prune(bopSent, 30)
    local bop = {} -- item key -> { link, quality, n = copies on this corpse }
    for slot = 1, GetNumLootItems() do
        local link = GetLootSlotLink(slot)
        if link and not ns.IsSecret(link) then
            local _, _, _, _, quality, _, isQuestItem = GetLootSlotInfo(slot)
            local slotType = GetLootSlotType and GetLootSlotType(slot)
            local guid = GetLootSourceInfo and GetLootSourceInfo(slot)
            if guid and ns.IsSecret(guid) then guid = nil end
            if ns.IsSecret(quality) then quality = LinkQuality(link) end
            -- Only loot from dead creatures is shared in Free For All. Skip bags, lockboxes,
            -- herbs, ore and chests (the leader can /ffa spin those by hand).
            local fromCreature = not guid or guid:find("^Creature") or guid:find("^Vehicle")
            local isItem = slotType == nil or slotType == 1
            if fromCreature and isItem and not isQuestItem and type(quality) == "number" and quality >= 2 then
                -- The same item's link is written differently for each player who looks at
                -- it, so an item is named by item id and name, never by its link.
                local item = ItemKey(link)
                if not seen[item] then
                    ns.Log("corpse: " .. link .. " q" .. quality .. " from " .. tostring(guid and guid:match("^%a+")))
                end
                seen[item] = time()
                if BindsOnPickup(link, slot) then
                    local b = bop[item] or { link = link, quality = quality, n = 0 }
                    b.n = b.n + 1
                    bop[item] = b
                end
            end
        end
    end
    for item, b in pairs(bop) do
        if ns.IsLeader() then
            OnBopSeen(b.link, b.quality, b.n)
        else
            -- The loot window is scanned several times while it is open; say it once.
            local sent = bopSent[item]
            if not sent or sent.n ~= b.n then
                bopSent[item] = { n = b.n, t = time() }
                local head = "B;" .. b.quality .. ";" .. b.n .. ";"
                ns.Send(head .. FitLink(b.link, 250 - #head))
            end
        end
    end
end

ns.On("LOOT_READY", ScanLoot)
ns.On("LOOT_OPENED", ScanLoot)
-- An item's data (and so whether it binds on pick-up) may arrive after the window opened.
ns.On("GET_ITEM_INFO_RECEIVED", function()
    if GetNumLootItems and GetNumLootItems() > 0 then ScanLoot() end
end)

local function SeenOnCorpse(item)
    return seen[item] ~= nil and time() - seen[item] <= SEEN_FOR
end

----------------------------------------------------------------------
-- Leader: decide the roll and tell everyone where the wheel stops
----------------------------------------------------------------------
local signals = {}  -- looter .. item -> { chat = n, report = n, t = time of the last one }
local onCorpse = {} -- item key -> { n = copies rolled on sight not picked up yet, t = when }
local picked = {}   -- item key -> times of its recent pick-ups
local sequence = 0
local ON_CORPSE_FOR = 2 * 3600 -- a roll on sight waits this long for its pick-up
local LATE_REPORT = 60         -- a sighting can arrive this long after the item was taken

-- Even shares: how many items each of `names` has won this session. Rolls already
-- started but still spinning count too, or two quick drops would go to the same player.
local underway = {} -- roll id -> { winner = full name, t = when it was started }

local function WinCounts(names)
    local counts, byName, recorded = {}, {}, {}
    for _, entry in ipairs(ns.SessionHistory()) do
        byName[entry.winner] = (byName[entry.winner] or 0) + 1
        if entry.id then recorded[entry.id] = true end
    end
    for id, roll in pairs(underway) do
        if recorded[id] or time() - roll.t > 120 then
            underway[id] = nil
        else
            byName[roll.winner] = (byName[roll.winner] or 0) + 1
        end
    end
    for i, full in ipairs(names) do counts[i] = byName[full] or 0 end
    return counts
end

-- Whoever has the fewest items; a tie is settled at random.
local function EvenWinner(counts)
    local fewest, up = math.huge, {}
    for i, n in ipairs(counts) do
        if n < fewest then fewest, up = n, { i } elseif n == fewest then up[#up + 1] = i end
    end
    return up[math.random(#up)]
end
ns.EvenWinner = EvenWinner

-- `holder` is who picked the item up, when known. It is sent along so every wheel can
-- say where the item is, also on clients that did not see the pick-up themselves.
function ns.StartRoll(link, holder)
    ns.Refresh()
    local names = ns.EligibleNames()
    if #names == 0 then return end
    sequence = sequence + 1
    local id = string.format("%x-%x", time() % 1048576, sequence)
    local even = ns.RollMode() == "even"
    local counts = even and WinCounts(names)
    local winner = even and EvenWinner(counts) or math.random(#names)
    local frac = math.random(150, 850)       -- where inside the winner's slice the pointer lands
    local turns = math.random(4, 6)          -- full turns before stopping
    local duration = even and 5000 or (6000 + 250 * math.random(0, 6))
    if even then underway[id] = { winner = names[winner], t = time() } end
    ns.Log("roll " .. id .. ": " .. link .. " among " .. #names .. ", winner " .. names[winner] ..
        (even and (" (even shares, had " .. counts[winner] .. ")") or ""))

    -- Player list, split so no message goes over the 255 byte limit.
    local chunk = ""
    for _, full in ipairs(names) do
        if chunk ~= "" and #chunk + #full + 1 > 200 then
            ns.Send("P;" .. id .. ";" .. chunk)
            chunk = ""
        end
        chunk = (chunk == "" and "" or (chunk .. ",")) .. full
    end
    ns.Send("P;" .. id .. ";" .. chunk)
    if holder then ns.Send("H;" .. id .. ";" .. holder) end
    -- Even shares: each player's items so far, in the order of the player list. Older
    -- versions of the addon ignore this and show a normal spin to the same winner.
    if even then ns.Send("E;" .. id .. ";" .. table.concat(counts, ",")) end
    local head = table.concat({ "S", id, #names, winner, frac, turns, duration, names[winner] }, ";") .. ";"
    ns.Send(head .. FitLink(link, 250 - #head))
end

-- Someone picked an item up. `source` is "chat" (a loot line) or "report" (their addon).
-- One pick-up gives at most one of each, so it is rolled when its source has now been
-- heard more often than the other: otherwise it is the twin of a signal already rolled.
local function OnPickup(looter, link, quality, source)
    if not ns.active or not ns.IsLeader() then return end
    Prune(signals, PAIR_WINDOW)
    local k = looter .. "|" .. ItemKey(link)
    local s = signals[k] or { chat = 0, report = 0 }
    signals[k] = s
    s.t = time()
    s[source] = s[source] + 1
    if s[source] <= s[source == "chat" and "report" or "chat"] then return end
    local item = ItemKey(link)
    local times = picked[item] or {}
    picked[item] = times
    times[#times + 1] = time()
    while times[1] and time() - times[1] > LATE_REPORT do table.remove(times, 1) end
    -- The pick-up of a bind-on-pick-up item that was already rolled on the corpse.
    local waiting = onCorpse[item]
    if waiting and waiting.n > 0 and time() - waiting.t <= ON_CORPSE_FOR then
        waiting.n = waiting.n - 1
        ns.Log(source .. ": " .. looter .. " picked up " .. link .. ", rolled on the corpse already")
        return
    end
    if quality < (ns.db.minQuality or 2) then return end
    if IsQuestItem(link) or Unwanted(link) then return end
    ns.Log(source .. ": " .. looter .. " picked up " .. link .. " q" .. quality)
    ns.StartRoll(link, looter)
end

-- A bind-on-pick-up item seen on a corpse, `count` copies of it. Several players may look
-- at the same corpse, at different times, so only copies beyond those already rolled on
-- sight (and not picked up yet), or just picked up, are new.
function OnBopSeen(link, quality, count)
    if not ns.active or not ns.IsLeader() then return end
    Prune(onCorpse, ON_CORPSE_FOR)
    local item = ItemKey(link)
    local waiting = onCorpse[item]
    local rolled = waiting and waiting.n or 0
    local recent = 0
    for _, t in ipairs(picked[item] or {}) do
        if time() - t <= LATE_REPORT then recent = recent + 1 end
    end
    local new = count - rolled - recent
    if new <= 0 then return end
    if quality < (ns.db.minQuality or 2) then return end
    if IsQuestItem(link) or Unwanted(link) then return end
    onCorpse[item] = { n = rolled + new, t = time() }
    for _ = 1, new do
        ns.Log("bind on pick-up, rolled on the corpse: " .. link .. " q" .. quality)
        ns.StartRoll(link)
    end
end

-- A member's addon: "this bind-on-pick-up item is on the corpse I am looking at".
ns.comm.B = function(sender, payload)
    local quality, count, link = payload:match("^(%d+);(%d+);(.+)$")
    if not link then return end
    OnBopSeen(link, tonumber(quality), tonumber(count))
end

-- A member's addon: "I picked this up, and it came off a creature."
-- (Version 1.2 and older sent L when merely seeing an item on a corpse; that is ignored.)
ns.comm.G = function(sender, payload)
    local quality, link = payload:match("^(%d+);(.+)$")
    if not link then return end
    OnPickup(sender, link, tonumber(quality), "report")
end

function ns.ManualSpin(link)
    if not IsInGroup() then
        ns.Print("You need to be in a group. Try /ffa test to see the wheel on your own.")
    elseif not ns.IsLeader() then
        ns.Print("Only the group leader can start a roll.")
    elseif not link or not link:find("|H", 1, true) then
        ns.Print("Shift-click an item into the command: /ffa spin [item link]")
    else
        ns.StartRoll(link)
    end
end

----------------------------------------------------------------------
-- Everyone: the game's "X receives loot: [item]" lines
----------------------------------------------------------------------
local holders = {} -- item key -> { name = who picked it up, t = when }

-- Turn the game's own sentence ("%s receives loot: %s.") into the text that stands
-- between the name and the item, so this works in every language.
local function Between(format, fallback)
    if type(format) ~= "string" then return fallback end
    format = format:gsub("%%%d%$", "%%")
    return format:match("^%%s(.-)%%s") or fallback
end

local function Lead(format, fallback)
    if type(format) ~= "string" then return fallback end
    format = format:gsub("%%%d%$", "%%")
    return format:match("^(.-)%%s") or fallback
end

-- Who a loot line is about: a roster name. Nil when nobody in the group fits; the second
-- value then says whether it was a "receives loot" line at all (quest rewards, crafted
-- and bought items arrive on the same event with other wording and are none of our business).
local function Looter(text, sender)
    local selfLead = Lead(LOOT_ITEM_SELF, "You receive loot: ")
    if text:sub(1, #selfLead) == selfLead then return ns.PlayerFull() end
    local middle = Between(LOOT_ITEM, " receives loot: ")
    local at = text:find(middle, 1, true)
    if not at then return nil, false end
    return ns.Resolve(text:sub(1, at - 1)) or ns.Resolve(sender), true
end

ns.On("CHAT_MSG_LOOT", function(text, playerName, _, _, playerName2)
    if not ns.active or ns.IsSecret(text) or type(text) ~= "string" then return end
    local link = text:match("(|c.-|Hitem:.-|h%[.-%]|h|r)") or text:match("(|Hitem:.-|h%[.-%]|h)")
    if not link then return end
    local quality = LinkQuality(link)
    if not quality or quality < 2 then return end
    local sender = (not ns.IsSecret(playerName2) and playerName2 ~= "" and playerName2) or
        (not ns.IsSecret(playerName) and playerName) or nil
    local looter, wasLoot = Looter(text, sender)
    if not looter then
        if wasLoot then ns.Log("loot line from nobody in the group: " .. text:gsub("|", "/"):sub(1, 90)) end
        return
    end
    local item = ItemKey(link)
    Prune(holders, REMEMBER)
    holders[item] = { name = looter, t = time() }
    ns.Fire("PICKUP", looter, link, item)
    -- A win that was announced as "still on the corpse" learns here who took the item.
    local history = ns.db.history
    for i = #history, math.max(#history - 30, 1), -1 do
        local entry = history[i]
        if not entry.holder and time() - entry.t <= REMEMBER and ItemKey(entry.link) == item then
            entry.holder = looter
            ns.Fire("HOLDER", entry)
            break
        end
    end

    if looter == ns.PlayerFull() then
        -- Our own pick-up: the loot window said whether it came off a creature (a lockbox
        -- opened from the bags must not be rolled).
        if not SeenOnCorpse(item) then return end
        if not ns.IsLeader() then
            local head = "G;" .. quality .. ";"
            ns.Send(head .. FitLink(link, 250 - #head))
            return
        end
    end
    OnPickup(looter, link, quality, "chat")
end)

-- Who is carrying an item: as the leader said when it started the roll, or else
-- whoever picked it up around the time of the roll.
local function HolderOf(spin)
    if spin.holder then return spin.holder end
    local holder = holders[ItemKey(spin.link)]
    if holder and holder.t >= spin.created - 60 then return holder.name end
end

-- For the other parts of the addon.
ns.HolderName = HolderOf
ns.LinkQuality = LinkQuality
ns.ItemKey = ItemKey

----------------------------------------------------------------------
-- Everyone: receive the leader's roll and spin the wheel
----------------------------------------------------------------------
local pending = {} -- rollId -> { owner = sender, names = {...} }

local function FromLeader(sender)
    local info = ns.roster.info[sender]
    if info and info.leader then return true end
    ns.Refresh()
    info = ns.roster.info[sender]
    if info and info.leader then return true end
    ns.Log("roll ignored, not from the leader: " .. tostring(sender))
    return false
end

ns.comm.P = function(sender, payload)
    if not FromLeader(sender) then return end
    local id, list = payload:match("^([^;]+);(.*)$")
    if not id then return end
    local roll = pending[id]
    if not roll or roll.owner ~= sender then
        roll = { owner = sender, names = {} }
        pending[id] = roll
    end
    for full in list:gmatch("[^,]+") do roll.names[#roll.names + 1] = full end
end

local rollHolders = {} -- rollId -> who picked the item up, as the leader said
local rollCounts = {}  -- rollId -> items each player had won before it (even shares)

ns.comm.E = function(sender, payload)
    if not FromLeader(sender) then return end
    local id, list = payload:match("^([^;]+);([%d,]+)$")
    if not id then return end
    local counts = {}
    for n in list:gmatch("%d+") do counts[#counts + 1] = tonumber(n) end
    rollCounts[id] = counts
end

ns.comm.H = function(sender, payload)
    if not FromLeader(sender) then return end
    local id, holder = payload:match("^([^;]+);(.+)$")
    if id then rollHolders[id] = ns.Resolve(holder) or holder end
end

ns.comm.S = function(sender, payload)
    if not ns.IsEnabled() then return end -- switched off: no wheel, no record
    if not FromLeader(sender) then return end
    local id, count, winner, frac, turns, duration, winnerName, link =
        payload:match("^([^;]+);(%d+);(%d+);(%d+);(%d+);(%d+);([^;]+);(.+)$")
    if not id then return end
    count, winner = tonumber(count), tonumber(winner)
    local roll = pending[id]
    pending[id] = nil
    local holder = rollHolders[id]
    rollHolders[id] = nil
    local counts = rollCounts[id]
    rollCounts[id] = nil
    local names = roll and roll.owner == sender and roll.names or {}
    -- If the player list did not arrive intact, still show and record the winner.
    if #names ~= count or names[winner] ~= winnerName then
        ns.Log("roll " .. id .. ": player list incomplete (" .. #names .. " of " .. count .. ")")
        names, winner, counts = { winnerName }, 1, nil
    end
    if counts and #counts ~= #names then counts = nil end
    ns.Wheel.Enqueue({
        id = id,
        owner = sender,
        names = names,
        winner = winner,
        frac = math.min(math.max(tonumber(frac), 50), 950) / 1000,
        turns = math.min(math.max(tonumber(turns), 2), 10),
        duration = math.min(math.max(tonumber(duration), 2000), 15000) / 1000,
        link = link,
        holder = holder,
        even = counts,
        created = time(),
    })
end

-- Called by the wheel when it has stopped. Returns a line saying where the item is.
function ns.OnSpinFinished(spin)
    local winner = spin.names[spin.winner]
    if spin.test then
        ns.Print("Demo: " .. ns.Short(winner) .. " would win " .. spin.link .. ".")
        return "Demo spin - nothing was rolled"
    end
    local holder = HolderOf(spin)
    local where, note
    if holder == winner then
        where, note = " - already in their bags.", "Already in their bags"
    elseif holder then
        where, note = " - " .. ns.Short(holder) .. " looted it, please trade it over.", ns.Short(holder) .. " has it  ·  please trade it over"
    else
        where, note = " - go loot it!", "Still on the corpse  ·  go loot it"
    end
    local entry = ns.AddHistory(winner, spin.link, holder, spin.id)
    local how = spin.even and " (even shares)" or ""
    ns.Print(ns.Colored(winner) .. " wins " .. spin.link .. how .. where)
    if spin.owner == ns.PlayerFull() and ns.db.announce then
        ns.SendChat("FFA Wheel: " .. ns.Short(winner) .. " wins " .. spin.link .. how .. where)
    end
    ns.Fire("WIN", entry, spin)
    return note
end

function ns.TestSpin()
    local names = ns.EligibleNames()
    if #names < 2 then
        local me = ns.PlayerFull() or "You-Realm"
        names = { me, "Thrall-Demo", "Jaina-Demo", "Sylvanas-Demo", "Anduin-Demo" }
    end
    local counts, winner
    if ns.RollMode() == "even" then
        counts = {}
        for i = 1, #names do counts[i] = math.random(0, 3) end
        winner = EvenWinner(counts)
    end
    ns.Wheel.Enqueue({
        id = "test" .. time(),
        owner = ns.PlayerFull(),
        names = names,
        even = counts,
        winner = winner or math.random(#names),
        frac = math.random(150, 850) / 1000,
        turns = 5,
        duration = 6,
        link = "|cffa335ee[Demo Epic of Testing]|r",
        created = time(),
        test = true,
    })
end
