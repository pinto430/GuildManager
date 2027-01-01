-- Startup, shared helpers and slash commands.
local addonName, ns = ...

ns.DAY = 24 * 60 * 60

local DEFAULTS = {
    showMinimapButton = true,
    minimapAngle = 225, -- degrees, counterclockwise from the right
    windowScale = 100, -- percent
    syncMinutes = 5,
    alerts = true,
    recordCombatLog = false,
    recordDungeonLog = false,
    recordFights = true,
    recordWorldFights = false,
    showLogControls = true,
    marketGrouping = "purpose", -- a key of Market.GROUPINGS
}

-- Tiny event bus between the data layer and the UI.
local listeners = {}

function ns.On(event, callback)
    listeners[event] = listeners[event] or {}
    table.insert(listeners[event], callback)
end

function ns.Fire(event, ...)
    for _, callback in ipairs(listeners[event] or {}) do
        callback(...)
    end
end

function ns.Now()
    return GetServerTime()
end

-- Some events come in bursts, so wait a moment and act once.
local waiting = {}
function ns.Soon(delay, callback)
    if waiting[callback] then return end
    waiting[callback] = true
    C_Timer.After(delay, function()
        waiting[callback] = nil
        callback()
    end)
end

function ns.Print(text)
    print("|cff66ccffGuild Manager:|r " .. text)
end

-- Makes text safe to show and send: no color/link codes or control characters,
-- and cut to a byte limit without splitting a UTF-8 character.
function ns.CleanText(text, maxBytes)
    if type(text) ~= "string" then return "" end
    text = strtrim((text:gsub("[%c|]", "")))
    if #text > maxBytes then
        local cut = maxBytes
        while cut > 0 do
            local nextByte = text:byte(cut + 1)
            if nextByte < 128 or nextByte >= 192 then break end
            cut = cut - 1
        end
        text = strtrim(text:sub(1, cut))
    end
    return text
end

-- Text in one of the addon's colors, such as ns.Grey("Offline").
for name, hex in pairs({ Grey = "888888", Yellow = "ffd100", Green = "40ff40", Orange = "ff8040", Red = "ff4040" }) do
    ns[name] = function(text) return "|cff" .. hex .. text .. "|r" end
end

-- "1 boss" or "2 bosses". plural is only needed if it isn't the word with an s.
function ns.Count(count, word, plural)
    return ("%d %s"):format(count, count == 1 and word or plural or word .. "s")
end

-- A copy whose own fields can be changed without touching the original.
function ns.Copy(original)
    local copy = {}
    for key, value in pairs(original) do copy[key] = value end
    return copy
end

-- A list with a copy of each entry.
function ns.CopyList(list)
    local copy = {}
    for index, entry in ipairs(list) do copy[index] = ns.Copy(entry) end
    return copy
end

-- The newest of some records, among those that isWanted(record) accepts, or nil.
function ns.Newest(records, isWanted)
    local newest
    for _, record in ipairs(records) do
        if isWanted(record) and (not newest or record.r > newest.r
            or record.r == newest.r and record.id < newest.id) then
            newest = record
        end
    end
    return newest
end

-- Whether the game hides any of these values from addons.
function ns.AnySecret(...)
    for index = 1, select("#", ...) do
        if issecretvalue((select(index, ...))) then return true end
    end
    return false
end

-- The raid or dungeon we are in, as { type = "raid" or "party", map, name, difficulty, difficultyName }.
-- nil if we are in neither, false if the game won't say.
function ns.InstanceHere()
    local name, instanceType, difficulty, difficultyName, _, _, _, map = GetInstanceInfo()
    if ns.AnySecret(name, instanceType, difficulty, difficultyName, map) then return false end
    if instanceType ~= "raid" and instanceType ~= "party" then return nil end
    return { type = instanceType, map = map, name = name, difficulty = difficulty, difficultyName = difficultyName }
end

-- Returns the value as a whole number within the limits, or nil if it isn't a number.
function ns.CleanInteger(value, low, high)
    if type(value) ~= "number" or value ~= value then return nil end
    return math.floor(math.max(low, math.min(high, value)))
end

-- A class such as "MAGE", or nil.
function ns.CleanClass(class)
    return type(class) == "string" and class:match("^%u+$") and class:sub(1, 20) or nil
end

-- One line of a table for a spreadsheet. Names come from other players, so nothing may start
-- a formula.
function ns.CsvLine(...)
    local cells = {}
    for index = 1, select("#", ...) do
        local text = tostring((select(index, ...)) or "")
        if text:find("^[=+%-@]") then text = "'" .. text end
        cells[index] = text:find('[,"]') and '"' .. text:gsub('"', '""') .. '"' or text
    end
    return table.concat(cells, ",")
end

-- An item is { i = itemID or nil, n = name, q = quantity }.
function ns.CleanItem(item)
    if type(item) ~= "table" then return nil end
    local name = ns.CleanText(item.n, 60)
    if name == "" then return nil end
    return {
        i = item.i and ns.CleanInteger(item.i, 1, 2 ^ 31 - 1),
        n = name,
        q = ns.CleanInteger(item.q, 1, 9999) or 1,
    }
end

-- Forever characters have a first name and a surname. UnitName returns the surname
-- where other WoW versions return the realm, and addon messages arrive from
-- "First Surname".
function ns.UnitFullName(unit)
    local first, second = UnitName(unit)
    if ns.AnySecret(first, second) then return nil end
    if second and second ~= "" and second ~= GetNormalizedRealmName() then
        return first .. " " .. second
    end
    return first
end

-- Removes our own realm from a sender name, in case the game adds it.
function ns.NormalizeName(name)
    local realm = GetNormalizedRealmName()
    if realm and realm ~= "" then
        local suffix = "-" .. realm
        if name:sub(-#suffix) == suffix then
            return name:sub(1, -#suffix - 1)
        end
    end
    return name
end

-- Our own guild messages come back to us, which shows the exact name others see.
-- If it differs from what we worked out, trust it and remember it.
function ns.ConfirmPlayerName(name)
    if name ~= ns.me then
        for guildKey, main in pairs(ns.db.mains) do
            if main == ns.me then ns.db.mains[guildKey] = name end
        end
        ns.me = name
        ns.db.names[UnitGUID("player")] = name
        ns.Fire("changed")
    end
end

local function UpdateGuild()
    local guildName = IsInGuild() and GetGuildInfo("player")
    local key = guildName and (guildName .. "|" .. (GetRealmName() or "")) or nil
    if key == ns.guildKey then return end
    ns.guildKey = key
    ns.guildName = guildName or nil
    ns.Store.Open(key)
    ns.Permissions.Reset()
    if key then
        ns.Permissions.UpdateRoster()
        ns.Sync.Start()
    else
        ns.Sync.Stop()
    end
    ns.Fire("changed")
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_GUILD_UPDATE")
events:RegisterEvent("GUILD_ROSTER_UPDATE")

local loggedIn = false

events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" and arg1 == addonName then
        GuildManagerDB = GuildManagerDB or {}
        for key, value in pairs(DEFAULTS) do
            if GuildManagerDB[key] == nil then
                GuildManagerDB[key] = value
            end
        end
        GuildManagerDB.guilds = GuildManagerDB.guilds or {}
        GuildManagerDB.names = GuildManagerDB.names or {}
        GuildManagerDB.specs = GuildManagerDB.specs or {}
        GuildManagerDB.places = GuildManagerDB.places or {}
        GuildManagerDB.recipes = GuildManagerDB.recipes or {}
        GuildManagerDB.members = GuildManagerDB.members or {}
        GuildManagerDB.mains = GuildManagerDB.mains or {}
        GuildManagerDB.setupDone = GuildManagerDB.setupDone or {}
        GuildManagerDB.runs = GuildManagerDB.runs or {}
        ns.db = GuildManagerDB
        ns.RegisterSettings()
        ns.UpdateMinimapButton()
    elseif event == "PLAYER_LOGIN" then
        -- UnitName isn't reliable on Forever before this point.
        loggedIn = true
        ns.me = ns.db.names[UnitGUID("player")] or ns.UnitFullName("player")
        ns.myClass = select(2, UnitClass("player"))
        ns.Comm.Start()
        C_GuildInfo.GuildRoster() -- ask for guild data
        UpdateGuild()
        if IsInGuild() and not ns.IsSetupDone() then
            ns.Print("Type /gman for a short setup.")
        end
    elseif loggedIn and (event == "PLAYER_GUILD_UPDATE" or event == "GUILD_ROSTER_UPDATE") then
        UpdateGuild()
        if event == "GUILD_ROSTER_UPDATE" then ns.Permissions.UpdateRoster() end
    end
end)

function GuildManager_OnCompartmentClick()
    ns.ToggleWindow()
end

SLASH_GUILDMANAGER1 = "/gman"
SLASH_GUILDMANAGER2 = "/guildmanager"
SlashCmdList.GUILDMANAGER = function(message)
    local command = strtrim(message):lower()
    if command == "settings" then
        ns.OpenSettings()
    elseif command == "setup" then
        ns.OpenSetup()
    elseif command == "sync" then
        ns.Print(ns.Sync.Now() and "Checking for updates..." or ns.Sync.StatusText())
    elseif command == "log" then
        ns.CombatLog.SetRecording(not ns.CombatLog.IsRecording())
    elseif command == "controls" then
        ns.ToggleLogControls()
    elseif command == "status" then
        ns.Print(ns.Sync.StatusText())
    else
        ns.ToggleWindow()
    end
end
