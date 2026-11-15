-- FFA Loot Wheel: spotting loot, and the leader deciding and broadcasting each roll.
--
-- A drop reaches the leader in one of two ways:
--   1. Corpse: someone with the addon opens a corpse and their addon reports what is on it.
--   2. Chat:   the game's own "X receives loot: [item]" line, which the leader sees for
--              everyone, so a drop is rolled even when the looter does not have the addon.
-- Both can happen for the same item (the corpse report, then the pick-up), so each roll
-- remembers what it is still expecting to hear and swallows it.
local ADDON, ns = ...

local REMEMBER = 30 * 60 -- seconds a corpse's item stays "already handled"
local PAIR_WINDOW = 20   -- seconds within which a corpse report and a chat line are the same drop

local function Hash(text)
    local h = 5381
    for i = 1, #text do h = (h * 31 + text:byte(i)) % 2147483647 end
    return string.format("%x", h)
end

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

-- Leader: is this an item the group does not want rolled?
local function Unwanted(link)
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
-- Every member: report items seen on a corpse
----------------------------------------------------------------------
local reported = {}

local function ScanLoot()
    if not ns.active or not GetNumLootItems then return end
    if IsFishingLoot and IsFishingLoot() then return end
    Prune(reported, REMEMBER)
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
                -- it, so the corpse's item is named by item id and name, never by its link.
                local item = ItemKey(link)
                local key = guid and Hash(guid .. item) or "0"
                local mine = key .. item
                -- Without a corpse id we can only tell repeats apart by time.
                local age = reported[mine] and (time() - reported[mine])
                if not age or (key == "0" and age > 60) then
                    reported[mine] = time()
                    ns.Log("corpse: " .. link .. " q" .. quality .. " from " .. tostring(guid and guid:match("^%a+")))
                    if ns.IsLeader() then
                        ns.OfferItem(link, quality, key, ns.PlayerFull())
                    else
                        local head = "L;" .. quality .. ";" .. key .. ";"
                        ns.Send(head .. FitLink(link, 250 - #head))
                    end
                end
            end
        end
    end
end

ns.On("LOOT_READY", ScanLoot)
ns.On("LOOT_OPENED", ScanLoot)

----------------------------------------------------------------------
-- Leader: decide the roll and tell everyone where the wheel stops
----------------------------------------------------------------------
local handled = {}     -- corpse item id -> time it was rolled
local expected = {}    -- item key -> { n = pick-up lines still to come, t = time }
local chatRolled = {}  -- item key -> time a roll was started from a chat line
local corpseRolled = {} -- item key -> time a roll was started from a corpse report
local sequence = 0
local SAME_DROP = 10   -- seconds within which two corpse reports of one item are the same drop

function ns.StartRoll(link)
    ns.Refresh()
    local names = ns.EligibleNames()
    if #names == 0 then return end
    sequence = sequence + 1
    local id = string.format("%x-%x", time() % 1048576, sequence)
    local winner = math.random(#names)
    local frac = math.random(150, 850)       -- where inside the winner's slice the pointer lands
    local turns = math.random(4, 6)          -- full turns before stopping
    local duration = 6000 + 250 * math.random(0, 6)
    ns.Log("roll " .. id .. ": " .. link .. " among " .. #names .. ", winner " .. names[winner])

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
    local head = table.concat({ "S", id, #names, winner, frac, turns, duration, names[winner] }, ";") .. ";"
    ns.Send(head .. FitLink(link, 250 - #head))
end

-- A corpse report, from our own loot window or from a member's addon.
function ns.OfferItem(link, quality, key, looter)
    if not ns.active or not ns.IsLeader() then return end
    if quality < (ns.db.minQuality or 2) then return end
    if Unwanted(link) then return end
    Prune(handled, REMEMBER)
    Prune(corpseRolled, REMEMBER)
    local item = ItemKey(link)
    local id = key .. item
    local age = handled[id] and (time() - handled[id])
    if age and (key ~= "0" or age <= 60) then return end -- someone already reported this drop
    handled[id] = time()
    -- Version 1.0 named a corpse's item by its link, which differs per player, so two
    -- members' reports of one drop did not match and it was rolled twice. A member
    -- still on that version is caught here: the same item again within a few seconds.
    if corpseRolled[item] and time() - corpseRolled[item] <= SAME_DROP then return end
    -- Already rolled a moment ago from the "receives loot" line of the same pick-up.
    -- (Not cleared: a second member's report of that corpse must be swallowed too.)
    if chatRolled[item] and time() - chatRolled[item] <= PAIR_WINDOW then return end
    corpseRolled[item] = time()
    local waiting = expected[item]
    expected[item] = { n = (waiting and waiting.n or 0) + 1, t = time() }
    ns.StartRoll(link)
end

ns.comm.L = function(sender, payload)
    local quality, key, link = payload:match("^(%d+);([^;]*);(.+)$")
    if not link then return end
    ns.OfferItem(link, tonumber(quality), key, sender)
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

    if not ns.IsLeader() then return end
    Prune(expected, REMEMBER)
    Prune(chatRolled, REMEMBER)
    local waiting = expected[item]
    if waiting and waiting.n > 0 then
        -- The pick-up of something already rolled from its corpse.
        waiting.n = waiting.n - 1
        if waiting.n == 0 then expected[item] = nil end
        return
    end
    -- Our own loot is rolled from the loot window, which also knows where it came from
    -- (a lockbox opened from the bags must not be rolled).
    if looter == ns.PlayerFull() then return end
    if quality < (ns.db.minQuality or 2) then return end
    if IsQuestItem(link) or Unwanted(link) then return end
    ns.Log("chat: " .. looter .. " picked up " .. link .. " q" .. quality)
    chatRolled[item] = time()
    ns.StartRoll(link)
end)

-- Who is carrying an item, if they picked it up around the time of the roll.
local function HolderOf(spin)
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

ns.comm.S = function(sender, payload)
    if not ns.IsEnabled() then return end -- switched off: no wheel, no record
    if not FromLeader(sender) then return end
    local id, count, winner, frac, turns, duration, winnerName, link =
        payload:match("^([^;]+);(%d+);(%d+);(%d+);(%d+);(%d+);([^;]+);(.+)$")
    if not id then return end
    count, winner = tonumber(count), tonumber(winner)
    local roll = pending[id]
    pending[id] = nil
    local names = roll and roll.owner == sender and roll.names or {}
    -- If the player list did not arrive intact, still show and record the winner.
    if #names ~= count or names[winner] ~= winnerName then
        ns.Log("roll " .. id .. ": player list incomplete (" .. #names .. " of " .. count .. ")")
        names, winner = { winnerName }, 1
    end
    ns.Wheel.Enqueue({
        id = id,
        owner = sender,
        names = names,
        winner = winner,
        frac = math.min(math.max(tonumber(frac), 50), 950) / 1000,
        turns = math.min(math.max(tonumber(turns), 2), 10),
        duration = math.min(math.max(tonumber(duration), 2000), 15000) / 1000,
        link = link,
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
    ns.Print(ns.Colored(winner) .. " wins " .. spin.link .. where)
    if spin.owner == ns.PlayerFull() and ns.db.announce then
        ns.SendChat("FFA Wheel: " .. ns.Short(winner) .. " wins " .. spin.link .. where)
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
    ns.Wheel.Enqueue({
        id = "test" .. time(),
        owner = ns.PlayerFull(),
        names = names,
        winner = math.random(#names),
        frac = math.random(150, 850) / 1000,
        turns = 5,
        duration = 6,
        link = "|cffa335ee[Demo Epic of Testing]|r",
        created = time(),
        test = true,
    })
end
