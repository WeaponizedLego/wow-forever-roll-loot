-- FFA Loot Wheel: addon-to-addon messages between group members.
-- Message types (fields split by ";", the item link is always last because links contain odd characters):
--   V;version                       "I have the addon"
--   Q                               "who has the addon?" (everyone answers with V)
--   G;quality;link                  a member picked up this item from a creature's corpse (for the leader)
--   B;quality;count;link            a member sees `count` copies of this bind-on-pick-up item on a corpse
--                                   (L;quality;key;link from version 1.2 and older meant "saw it"; ignored)
--   P;rollId;name,name,...          leader: the players on the wheel, in order (may take several messages)
--   H;rollId;name                   leader: who picked the item up and holds it (before S; not for /ffa spin)
--   S;rollId;count;winner;frac;turns;ms;winnerName;link
--                                   leader: spin now and stop on slice `winner`, `frac`/1000 of the way into it
local ADDON, ns = ...

ns.comm = {} -- handlers by message type: fn(sender, payload)

local function Channel()
    if LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
    if IsInRaid() then return "RAID" end
    if IsInGroup() then return "PARTY" end
end
ns.Channel = Channel

-- Outgoing messages go through a small queue: one every 0.25s keeps us under the
-- client's throttle, and a message that is refused (for example during a messaging
-- lockdown in an encounter) is retried instead of lost.
local queue, timer, MAX_TRIES = {}, 0, 120

local function TrySend(msg)
    local channel = Channel()
    if not channel then return true end -- left the group: nothing to tell anyone
    local send = C_ChatInfo and C_ChatInfo.SendAddonMessage or SendAddonMessage
    local ok, result = pcall(send, ns.PREFIX, msg, channel)
    if not ok or result == false then return false end
    if type(result) == "number" and result ~= 0 then return false end
    return true
end

local pump = CreateFrame("Frame")
pump:Hide()
pump:SetScript("OnUpdate", function(self, elapsed)
    timer = timer + elapsed
    if timer < 0.25 then return end
    timer = 0
    local item = queue[1]
    if not item then
        self:Hide()
        return
    end
    item.tries = item.tries + 1
    local sent = TrySend(item.msg)
    if not sent and item.tries == 1 then ns.Log("send refused, retrying: " .. item.msg:sub(1, 40)) end
    if not sent and item.tries >= MAX_TRIES then ns.Log("send given up: " .. item.msg:sub(1, 40)) end
    if sent or item.tries >= MAX_TRIES then
        table.remove(queue, 1)
    end
end)

function ns.Send(msg)
    queue[#queue + 1] = { msg = msg, tries = 0 }
    pump:Show()
end

function ns.SendChat(text)
    local channel = Channel()
    if not channel then return end
    local send = C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage
    pcall(send, text, channel)
end

ns.On("PLAYER_LOGIN", function()
    local register = C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix or RegisterAddonMessagePrefix
    if register then pcall(register, ns.PREFIX) end
end)

ns.On("CHAT_MSG_ADDON", function(prefix, text, _, sender)
    if prefix ~= ns.PREFIX or ns.IsSecret(text) then return end
    -- Only listen to people who are in our group right now.
    local raw = sender
    sender = ns.Resolve(raw)
    if not sender then
        ns.Refresh()
        sender = ns.Resolve(raw)
        if not sender then
            ns.Log("addon message from someone not in the roster: " .. tostring(raw))
            return
        end
    end
    local kind, payload = text:match("^(%a);?(.*)$")
    local handler = kind and ns.comm[kind]
    if handler then handler(sender, payload) end
end)

----------------------------------------------------------------------
-- Who has the addon
----------------------------------------------------------------------
local versions = {}

function ns.SendHello()
    ns.Send("V;" .. ns.VERSION)
end

ns.comm.V = function(sender, payload)
    versions[sender] = payload
end

local lastHello = 0
ns.comm.Q = function()
    -- Several people may ask at once; one answer covers them all.
    if time() - lastHello < 10 then return end
    lastHello = time()
    ns.SendHello()
end

-- Called when the wheel becomes active: find out who has the addon and warn if
-- the leader does not, because then nobody is there to own the rolls.
function ns.OnActivated()
    ns.Send("Q")
    C_Timer.After(8, function()
        local leader = ns.LeaderName()
        if ns.active and leader and leader ~= ns.PlayerFull() and not versions[leader] then
            ns.Print("|cffff4040" .. ns.Short(leader) .. " (leader) does not seem to have the addon.|r " ..
                "No rolls will happen until the leader installs it or passes lead.")
        end
    end)
end

function ns.WhoHasAddon()
    if not IsInGroup() then
        ns.Print("You are not in a group.")
        return
    end
    ns.Send("Q")
    ns.Print("Checking who has the addon...")
    C_Timer.After(3, function()
        ns.Refresh()
        for _, full in ipairs(ns.roster.list) do
            local version = versions[full]
            ns.Print("  " .. ns.Colored(full) .. ": " ..
                (version and ("|cff40ff40v" .. version .. "|r") or "|cffff4040not found|r (they still see winners in chat)"))
        end
    end)
end
