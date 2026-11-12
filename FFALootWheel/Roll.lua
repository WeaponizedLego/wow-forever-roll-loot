-- FFA Loot Wheel: spotting loot, and the leader deciding and broadcasting each roll.
local ADDON, ns = ...

local REMEMBER = 30 * 60 -- seconds a corpse's item stays "already handled"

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

local function Prune(seen, maxAge)
    local now = time()
    for key, t in pairs(seen) do
        if now - t > maxAge then seen[key] = nil end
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
            -- Only loot from dead creatures is shared in Free For All. Skip bags, lockboxes,
            -- herbs, ore and chests (the leader can /ffa spin those by hand).
            local fromCreature = not guid or guid:find("^Creature") or guid:find("^Vehicle")
            local isItem = slotType == nil or slotType == 1
            if fromCreature and isItem and not isQuestItem and type(quality) == "number" and quality >= 2 then
                local key = guid and Hash(guid .. link) or "0"
                local mine = key .. link
                -- Without a corpse id we can only tell repeats apart by time.
                local age = reported[mine] and (time() - reported[mine])
                if not age or (key == "0" and age > 60) then
                    reported[mine] = time()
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
local handled = {}
local sequence = 0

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

function ns.OfferItem(link, quality, key, looter)
    if not ns.active or not ns.IsLeader() then return end
    if quality < (ns.db.minQuality or 2) then return end
    Prune(handled, REMEMBER)
    local id = key .. link
    local age = handled[id] and (time() - handled[id])
    if age and (key ~= "0" or age <= 60) then return end -- someone already reported this drop
    handled[id] = time()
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
-- Everyone: receive the leader's roll and spin the wheel
----------------------------------------------------------------------
local pending = {} -- rollId -> { owner = sender, names = {...} }

local function FromLeader(sender)
    local info = ns.roster.info[sender]
    if info and info.leader then return true end
    ns.Refresh()
    info = ns.roster.info[sender]
    return info and info.leader or false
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
    })
end

-- Called by the wheel when it has stopped.
function ns.OnSpinFinished(spin)
    local winner = spin.names[spin.winner]
    if spin.test then
        ns.Print("Demo: " .. ns.Short(winner) .. " would win " .. spin.link .. ".")
        return
    end
    ns.AddHistory(winner, spin.link)
    ns.Print(ns.Colored(winner) .. " wins " .. spin.link .. "!")
    if spin.owner == ns.PlayerFull() and ns.db.announce then
        ns.SendChat("FFA Wheel: " .. ns.Short(winner) .. " wins " .. spin.link .. " - go loot it!")
    end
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
        test = true,
    })
end
