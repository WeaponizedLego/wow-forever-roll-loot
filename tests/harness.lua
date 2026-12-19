-- A stand-in for the game, enough to run FFALootWheel outside it.
--
-- Run tests from the repository root:   lua tests/test_roll.lua     (one file)
--                                       lua tests/run.lua           (all of them)
--
-- A test file starts with   local H = dofile("tests/harness.lua")
-- and then builds a party:
--
--   local glen, bob = H.newClient("Glen"), H.newClient("Bob")   -- two players WITH the addon
--   H.login()                    -- fires PLAYER_LOGIN on every client and lets a second pass
--   bob.loot = { { link = H.link(5000, "Ranger Cloak", 2), quality = 2, guid = H.GUID } }
--   bob.fire("LOOT_READY")       -- any game event, with its arguments
--   H.pickup("Ann", link)        -- the game's "receives loot" line, as each client sees it
--   H.pump(14)                   -- let 14 seconds pass (timers and OnUpdate run)
--   H.check(cond, "what should be true")
--   H.finish()                   -- prints the verdict and exits non-zero on failure
--
-- The world: H.world.members (default Glen, Bob, Ann), H.world.leader ("Glen"),
-- H.world.ffa (true), H.world.chat (group chat lines sent), H.world.addonMsgs,
-- H.world.bop (item id -> true for items that bind on pick-up).
-- A client: .name, .ns (the addon's namespace), .env (its globals, e.g. env.FFALootWheelDB),
-- .out (lines the addon printed), .frames (every frame it made), .fire(event, ...),
-- .slash("history"), .loot (what its loot window holds).
--
-- Widgets are loose: any method the mock does not know returns nothing and does not
-- fail, so a test proves logic, not that a widget method exists in the real game.
-- Known ones keep state you can check: Show/Hide/IsShown, SetText/GetText, SetPoint
-- (kept in .point), SetScript (kept in .scripts; call widget.scripts.OnClick(widget)),
-- and children made with CreateTexture/CreateFontString/CreateLine are in .children.
--
-- To give the game more API for your test (bags, a trade window, the minimap ...),
-- call H.extend(function(client, env) env.Something = ... end) BEFORE H.newClient.
local H = {}

H.ADDON_DIR = os.getenv("FFA_ADDON_DIR") or "FFALootWheel"
H.REALM = "Shard"
H.SURNAMES = { Glen = "Stone", Bob = "Reed", Ann = "Vale", Cy = "Marsh", Dee = "Holt" }
H.GUID = "Creature-0-4444-0-11-12345-0000ABCDEF"
H.world = { ffa = true, leader = "Glen", members = { "Glen", "Bob", "Ann" }, chat = {}, addonMsgs = {}, bop = {} }
H.clients = {}

local now = 1000000.0
local extensions = {}
local failures, checks = 0, 0

function H.now() return now end

function H.extend(fn) extensions[#extensions + 1] = fn end

-- An item link as this client writes them. `viewer` stands for the part of a link that
-- differs from player to player looking at the same item (the real game has one).
function H.link(id, name, quality, viewer)
    return "|cnIQ" .. (quality or 2) .. ":|Hitem:" .. id .. "::::::::40:" .. (viewer or 1485) .. ":::::::::|h[" .. name .. "]|h|r"
end

local function readFile(path)
    local f = assert(io.open(path, "rb"), "cannot open " .. path .. " (run from the repository root)")
    local s = f:read("a")
    f:close()
    return s
end

-- The addon's Lua files, in the order its .toc lists them.
local function tocFiles()
    local files = {}
    for line in readFile(H.ADDON_DIR .. "/FFALootWheel.toc"):gmatch("[^\r\n]+") do
        if line:match("%.lua%s*$") and not line:match("^%s*#") then files[#files + 1] = line:match("^%s*(.-)%s*$") end
    end
    return files
end

function H.newWidget(client, kind, name)
    local w = { kind = kind, name = name, shown = true, scripts = {}, events = {}, children = {} }
    local methods = {}
    function methods:SetScript(script, fn) self.scripts[script] = fn end
    function methods:GetScript(script) return self.scripts[script] end
    function methods:HookScript(script, fn)
        local old = self.scripts[script]
        self.scripts[script] = old and function(...) old(...) fn(...) end or fn
    end
    function methods:RegisterEvent(e) self.events[e] = true end
    function methods:UnregisterEvent(e) self.events[e] = nil end
    function methods:Show() self.shown = true end
    function methods:Hide() self.shown = false end
    function methods:SetShown(v) self.shown = v and true or false end
    function methods:IsShown() return self.shown end
    function methods:IsVisible() return self.shown end
    function methods:IsMouseOver() return false end
    function methods:GetName() return self.name end
    function methods:SetText(t) self.text = t end
    function methods:GetText() return self.text end
    function methods:SetPoint(...) self.point = { ... } end
    function methods:SetEndPoint(...) self.endPoint = { ... } end
    function methods:SetTexture(t) self.texture = t end
    function methods:GetTexture() return self.texture end
    function methods:SetChecked(v) self.checked = v and true or false end
    function methods:GetChecked() return self.checked end
    local function child(k)
        return function(self)
            local c = H.newWidget(client, k)
            table.insert(self.children, c)
            return c
        end
    end
    methods.CreateTexture = child("Texture")
    methods.CreateFontString = child("FontString")
    methods.CreateLine = child("Line")
    methods.CreateMaskTexture = child("Mask")
    return setmetatable(w, { __index = function(_, k)
        if methods[k] then return methods[k] end
        return function() end
    end })
end

local function unitToName(client, unit)
    if unit == "player" then return client.name end
    local others = {}
    for _, m in ipairs(H.world.members) do if m ~= client.name then others[#others + 1] = m end end
    local i = tonumber(unit:match("^party(%d+)$"))
    return i and others[i]
end

function H.newClient(name)
    local world = H.world
    local client = { name = name, frames = {}, timers = {}, out = {}, loot = {} }
    local env = setmetatable({}, { __index = _G })
    client.env = env
    env.CreateFrame = function(kind, gname, parent)
        local f = H.newWidget(client, kind, gname)
        f.parent = parent
        table.insert(client.frames, f)
        if gname then env[gname] = f end
        return f
    end
    env.UIParent = H.newWidget(client, "Frame", "UIParent")
    env.Minimap = H.newWidget(client, "Frame", "Minimap")
    env.GameTooltip = H.newWidget(client, "Tooltip", "GameTooltip")
    env.UISpecialFrames = {}
    env.SlashCmdList = {}
    env.STANDARD_TEXT_FONT = "font"
    env.UNKNOWNOBJECT = "Unknown"
    env.RAID_CLASS_COLORS = { MAGE = { r = 0.25, g = 0.78, b = 0.92 } }
    env.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) table.insert(client.out, m) end }
    -- A failing part of the addon must fail the test, not be swallowed.
    env.geterrorhandler = function() return function(err) error(err, 0) end end
    env.time = function() return math.floor(now) end
    env.GetTime = function() return now end
    env.date = os.date
    env.InCombatLockdown = function() return false end
    env.C_Timer = { After = function(d, fn) table.insert(client.timers, { at = now + d, fn = fn }) end }
    env.GetNormalizedRealmName = function() return H.REALM end
    env.UnitName = function(unit) local n = unitToName(client, unit); return n, n and H.SURNAMES[n] end
    env.C_NameUtil = { ReplaceSurnameSeparatorWithLinkSeparator = function(s) return s end }
    env.UnitExists = function(unit) return unitToName(client, unit) ~= nil end
    env.UnitClass = function() return "Mage", "MAGE" end
    env.UnitIsConnected = function() return true end
    env.UnitIsGroupLeader = function(unit) return unitToName(client, unit) == world.leader end
    env.IsInGroup = function(cat) if cat then return false end return #world.members > 1 end
    env.IsInRaid = function() return false end
    env.GetNumGroupMembers = function() return #world.members end
    env.Enum = { LootMethod = { Freeforall = 0, Group = 3 } }
    env.C_PartyInfo = { GetLootMethod = function() return world.ffa and 0 or 3 end }
    env.C_ChatInfo = {
        RegisterAddonMessagePrefix = function() return true end,
        SendAddonMessage = function(prefix, msg, channel)
            assert(#msg <= 255, "addon message too long: " .. #msg)
            assert(channel == "PARTY", "unexpected channel " .. tostring(channel))
            table.insert(world.addonMsgs, { from = name, msg = msg })
            for _, c in pairs(H.clients) do c.fire("CHAT_MSG_ADDON", prefix, msg, channel, name .. "-" .. H.SURNAMES[name]) end
            return 0
        end,
        SendChatMessage = function(text, channel) table.insert(world.chat, { from = name, text = text, channel = channel }) end,
    }
    env.GetNumLootItems = function() return #client.loot end
    env.GetLootSlotLink = function(i) return client.loot[i].link end
    env.GetLootSlotInfo = function(i) local s = client.loot[i]; return 1, "n", 1, nil, s.quality, false, s.quest end
    env.GetLootSlotType = function(i) return client.loot[i].type or 1 end
    env.GetLootSourceInfo = function(i) return client.loot[i].guid end
    env.PlaySound = function() end
    -- Item ids 7000 and 7001 are crafting materials (trade goods, reagent); the rest is armour.
    -- Items listed in H.world.bop bind on pick-up (GetItemInfo's 14th value, bindType 1).
    env.C_Item = {
        GetItemInfoInstant = function(link)
            local id = tonumber(link:match("item:(%d+)"))
            return id, "t", "s", "", 1, ({ [7000] = 7, [7001] = 5 })[id] or 4, 0
        end,
        GetItemInfo = function(link)
            local id = tonumber(link:match("item:(%d+)"))
            return link:match("%[(.-)%]"), link, 2, 40, 40, "Armor", "Misc", 1, "", 0, 0, 4, 0,
                world.bop[id] and 1 or 0
        end,
    }

    client.fire = function(event, ...)
        for _, f in ipairs(client.frames) do
            if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
        end
    end
    client.slash = function(text) env.SlashCmdList["FFALOOTWHEEL"](text) end

    for _, extend in ipairs(extensions) do extend(client, env) end

    local ns = {}
    client.ns = ns
    for _, file in ipairs(tocFiles()) do
        local chunk = assert(load(readFile(H.ADDON_DIR .. "/" .. file), "@" .. file, "t", env))
        chunk("FFALootWheel", ns)
    end
    H.clients[name] = client
    return client
end

function H.login()
    for _, c in pairs(H.clients) do c.fire("PLAYER_LOGIN") end
    H.pump(1)
end

-- Tell every client the group or its loot method changed (after editing H.world).
function H.groupChanged()
    for _, c in pairs(H.clients) do
        c.fire("GROUP_ROSTER_UPDATE")
        c.fire("PARTY_LOOT_METHOD_CHANGED")
        c.fire("PARTY_LEADER_CHANGED")
    end
    H.pump(1)
end

function H.pump(seconds)
    local step = 0.05
    for _ = 1, math.floor(seconds / step + 0.5) do
        now = now + step
        for _, c in pairs(H.clients) do
            local due = {}
            for i = #c.timers, 1, -1 do
                if c.timers[i].at <= now then table.insert(due, table.remove(c.timers, i)) end
            end
            for _, t in ipairs(due) do t.fn() end
            for _, f in ipairs(c.frames) do
                if f.shown and f.scripts.OnUpdate then f.scripts.OnUpdate(f, step) end
            end
        end
    end
end

-- A pick-up as the game reports it: "You receive loot" to the looter, "X receives loot"
-- to the rest. `verb` "item" gives the wording of quest rewards and bought items.
function H.pickup(name, link, verb)
    for _, c in pairs(H.clients) do
        local text = c.name == name and ("You receive " .. (verb or "loot") .. ": " .. link .. ".")
            or (name .. " " .. H.SURNAMES[name] .. " receives " .. (verb or "loot") .. ": " .. link .. ".")
        c.fire("CHAT_MSG_LOOT", text, "", "", "", "")
    end
end

function H.section(title) print(title) end

function H.check(cond, what)
    checks = checks + 1
    print((cond and "  ok   " or "  FAIL ") .. what)
    if not cond then failures = failures + 1 end
end

-- Does any line of `list` match the Lua pattern?
function H.has(list, pattern)
    for _, line in ipairs(list) do if line:find(pattern) then return true end end
    return false
end

-- Every text a client's windows show right now, for "is this on screen" checks.
function H.texts(client, root)
    local found = {}
    -- rawget: a field a mock widget does not have reads as a method, not as nil.
    local function walk(w)
        if not w.shown then return end
        local text = rawget(w, "text")
        if type(text) == "string" and text ~= "" then found[#found + 1] = text end
        for _, c in ipairs(w.children) do walk(c) end
        -- Frames made with CreateFrame(kind, name, parent) hang off their parent too.
        for _, f in ipairs(client and client.frames or {}) do
            if rawget(f, "parent") == w then walk(f) end
        end
    end
    if root then
        walk(root)
    else
        for _, f in ipairs(client.frames) do
            if rawget(f, "parent") == nil or rawget(f, "parent") == client.env.UIParent then walk(f) end
        end
    end
    return found
end

function H.finish()
    print(failures == 0 and ("\nALL PASSED (" .. checks .. " checks)") or ("\n" .. failures .. " FAILED of " .. checks))
    os.exit(failures == 0 and 0 or 1)
end

return H
