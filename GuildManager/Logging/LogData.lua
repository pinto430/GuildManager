-- Timelines and uptimes of boss fights, which only the combat log has. Addons can't read that file, so
-- tools/log-viewer turns it into text (export.js explains the format), which the player pastes. A helper program
-- can also put such texts in another addon, as the global list GuildManagerLogData, which is read at login.
-- What was read is kept as fight.log of the fight in Fights that it belongs to.
local _, ns = ...

local LogData = {}
ns.LogData = LogData

local MARK = "^GML1:([%w+/]+=*)$"
local MAX_LOGS = 60 -- fights that keep theirs
local MAX_APART = 120 -- seconds between the end of a fight in the log and in the stats
local MAX_COLUMNS, MAX_ENTRIES = 200, 80
local MAX_LENGTH = 24 * 60 * 60

-- Each of these returns only what it knows, as the text may have been made by anyone.
local function List(value, most, clean)
    local list = {}
    if type(value) ~= "table" then return list end
    for index = 1, math.min(#value, most) do
        local entry = clean(value[index])
        if entry then table.insert(list, entry) end
    end
    return list
end

local function Amount(value) return ns.CleanInteger(value, 0, 2 ^ 40) or 0 end

local function Second(value)
    return type(value) == "number" and value == value and math.max(0, math.min(MAX_LENGTH, value)) or nil
end

local function Name(value) return ns.CleanText(value, 80) end

local function Levels(value)
    return type(value) == "string" and value:match("^[%a-]+$") and value:sub(1, MAX_COLUMNS) or ""
end

local function Player(player)
    if type(player) ~= "table" then return nil end
    return {
        n = Name(player.n), h = Levels(player.h), w = Levels(player.w), k = Name(player.k),
        m = ns.CleanInteger(player.m, 0, 100) or 100, x = List(player.x, 20, Second),
    }
end

local function Ability(ability)
    if type(ability) ~= "table" then return nil end
    return { n = Name(ability.n), s = Name(ability.s), t = List(ability.t, MAX_COLUMNS, Second) }
end

local function Aura(aura)
    if type(aura) ~= "table" then return nil end
    return {
        s = Name(aura.s), f = Name(aura.f), d = aura.d == 1 or nil, p = ns.CleanInteger(aura.p, 0, 100) or 0,
        c = ns.CleanInteger(aura.c, 0, 100000) or 0, w = List(aura.w, MAX_COLUMNS, Second),
    }
end

local function Unit(unit)
    if type(unit) ~= "table" then return nil end
    return { n = Name(unit.n), b = unit.b == 1 or nil, r = List(unit.r, MAX_ENTRIES, Aura) }
end

local function Missed(try)
    if type(try) ~= "table" then return nil end
    return { n = Name(try.n), s = Name(try.s), e = Name(try.e), r = Name(try.r), t = Second(try.t) }
end

local function Log(fight)
    local seconds = type(fight) == "table" and ns.CleanInteger(fight.l, 1, MAX_LENGTH)
    local step = seconds and ns.CleanInteger(fight.s, 1, MAX_LENGTH)
    if not step or seconds / step > MAX_COLUMNS then return nil end
    return {
        l = seconds, s = step,
        d = List(fight.d, MAX_COLUMNS, Amount), t = List(fight.t, MAX_COLUMNS, Amount),
        h = List(fight.h, MAX_COLUMNS, Amount), p = List(fight.p, MAX_ENTRIES, Player),
        a = List(fight.a, MAX_ENTRIES, Ability), u = List(fight.u, MAX_ENTRIES, Unit),
        m = type(fight.m) == "table" and List(fight.m, MAX_ENTRIES, Missed) or nil, -- older texts have none
    }
end

local function Decode(text)
    local packed = type(text) == "string" and text:gsub("%s", ""):match(MARK)
    if not packed then return nil end
    local isRead, data = pcall(function()
        return C_EncodingUtil.DeserializeJSON(C_EncodingUtil.DecompressString(C_EncodingUtil.DecodeBase64(packed),
            Enum.CompressionMethod.Zlib))
    end)
    return isRead and type(data) == "table" and data.v == 1 and type(data.f) == "table" and data.f or nil
end

-- The saved fight with this boss that ended at about this time, or nil.
local function FindFight(encounterID, at)
    local best, bestApart
    for _, fight in ipairs(ns.Fights.List()) do
        local apart = fight.e and fight.e == encounterID and math.abs(fight.at - at)
        if apart and apart <= MAX_APART and (not bestApart or apart < bestApart) then best, bestApart = fight, apart end
    end
    return best
end

-- Adds the logs in a text to the saved fights. Returns how many were added, how many the fights already had, and how
-- many belong to no saved fight. Returns nil if it isn't such a text.
function LogData.Add(text)
    local fights = Decode(text)
    if not fights then return nil end
    local added, known, unmatched = 0, 0, 0
    for _, entry in ipairs(fights) do
        local log = Log(entry)
        local fight = log and type(entry.at) == "number" and FindFight(entry.e, entry.at)
        if not fight then
            unmatched = unmatched + 1
        elseif fight.log and (fight.log.m and not log.m or fight.log.l == log.l and (fight.log.m or not log.m)) then
            known = known + 1
        else
            fight.log, added = log, added + 1
        end
    end
    local kept = 0
    for _, fight in ipairs(ns.Fights.List()) do -- newest first
        if fight.log then
            kept = kept + 1
            if kept > MAX_LOGS then fight.log = nil end
        end
    end
    if added > 0 then ns.Fire("changed") end
    return added, known, unmatched
end

-- What happened, for the player.
function LogData.Summary(added, known, unmatched)
    local text = added > 0 and ("Added timelines and uptimes to %s."):format(ns.Count(added, "boss fight"))
        or "Nothing new was added."
    if known > 0 then text = text .. (" %s already had them."):format(ns.Count(known, "fight")) end
    if unmatched > 0 then
        text = text .. (" %s skipped, because you have no saved stats of them."):format(ns.Count(unmatched, "fight"))
    end
    return text
end

-- Why a fight has no data from the log, for the player.
function LogData.WhyNone(fight)
    return fight.isWhole and "Select one of the boss fights on the left."
        or not fight.e and "Data from the combat log covers only boss fights."
        or "Nothing from the combat log was added to this fight yet.\n\nOpen the log in the log viewer, "
        .. "press Copy for addon there, and paste it here with Add log data."
end

-- A level from 0 to 1 of a player's health or power in a column, or nil if it isn't known.
function LogData.Level(levels, column)
    local byte = levels:byte(column)
    if not byte or byte == 45 then return nil end -- "-"
    return math.min(1, (byte >= 97 and byte - 97 + 26 or byte - 65) / 50)
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function()
    local texts, total = GuildManagerLogData, 0
    if type(texts) ~= "table" then return end
    GuildManagerLogData = nil -- it can be large
    LogData.helperTexts = #texts
    for _, text in ipairs(texts) do
        local added = LogData.Add(text)
        if not added then ns.Print("The log helper's data couldn't be read. It may be of another version.") end
        total = total + (added or 0)
    end
    if total > 0 then ns.Print(LogData.Summary(total, 0, 0)) end
end)
