-- What each guild rank may do.
--
-- The guild master's choice is a shared record. Every member's addon checks the author of
-- each post against the guild roster, so a post from someone without permission stays
-- hidden even if they changed their own copy of the addon.
-- Ranks are numbered as in the game's guild settings: 1 is the guild master.
local _, ns = ...

local Permissions = {}
ns.Permissions = Permissions

local Store = ns.Store

local GUILD_MASTER = 1
local MAX_RANKS = 10
-- Ranks that can always do everything, by name: lower case, with - for spaces.
local ALWAYS_ALLOWED = { ["fire-rabbit"] = true }
local LIFETIME = 365 * ns.DAY
local RENEW_BELOW = 300 * ns.DAY

-- short is the permission's name in the shared record. Until the guild master chooses,
-- everyone has those marked isOpen, and the rank below the guild master has the others.
Permissions.LIST = {
    { key = "raid", short = "cr", name = "Create raids", help = "Plan raids and confirm who comes." },
    { key = "profile", short = "cp", name = "Raid profiles",
        help = "Edit the required and recommended items each raid starts with." },
    { key = "history", short = "ch", name = "Record raids",
        help = "Their addon records bosses, members and loot of guild raids for the History tab." },
    { key = "guild", short = "cg", name = "Guild requests",
        help = "Ask for items the whole guild benefits from, such as flasks for a raid." },
    { key = "request", short = "cw", name = "Requests", isOpen = true, help = "Ask for items for themselves." },
    { key = "sell", short = "cs", name = "Sell items", isOpen = true, help = "Offer items for sale." },
}

local ranks = {} -- [name] = rank number
local online = {} -- [name] = true
local isComplete = false -- true once every member is known, ourselves included

-- Settings contents: for each permission's short name, the list of ranks that have it.
Store.DefineKind("G", false, function(data)
    local clean = {}
    for _, permission in ipairs(Permissions.LIST) do
        local list, seen = data[permission.short], {}
        if type(list) == "table" then
            local kept = {}
            for index = 1, MAX_RANKS do
                local rank = ns.CleanInteger(list[index], 1, MAX_RANKS)
                if rank and rank ~= GUILD_MASTER and not seen[rank] then
                    seen[rank] = true
                    table.insert(kept, rank)
                end
            end
            clean[permission.short] = kept
        end
    end
    return clean
end, LIFETIME + ns.DAY)

local function MyRank()
    local _, _, rankIndex = GetGuildInfo("player")
    return rankIndex and rankIndex + 1
end

local function RankOf(name)
    return name == ns.me and MyRank() or ranks[name]
end

-- The guild master and the ranks named above can't be turned off.
local function IsAlwaysAllowed(rank)
    if rank == GUILD_MASTER then return true end
    local name = GuildControlGetRankName(rank)
    return name ~= nil and ALWAYS_ALLOWED[strtrim(name):lower():gsub("[%s%-]+", "-")] == true
end

local function CurrentSettings()
    return ns.Newest(Store.List("G"), function(record)
        local rank = RankOf(record.a)
        -- Former guild masters may have left settings behind.
        return rank == GUILD_MASTER or not rank and not isComplete
    end)
end

-- [key][rank] = true, as chosen by the guild master, or the defaults if settings is nil.
-- Ranks that are always allowed aren't necessarily listed.
local function ReadSettings(settings)
    local allowed = {}
    for _, permission in ipairs(Permissions.LIST) do
        local set, list = {}, settings and settings.d[permission.short]
        if list then
            for _, rank in ipairs(list) do set[rank] = true end
        else
            for rank = 2, permission.isOpen and MAX_RANKS or 2 do set[rank] = true end
        end
        allowed[permission.key] = set
    end
    return allowed
end

-- Every raid and listing shown asks for this, so keep it until the settings are another record.
local allowedRanks, allowedFrom

local function AllowedRanks()
    local settings = CurrentSettings()
    if not allowedRanks or allowedFrom ~= settings then
        allowedRanks, allowedFrom = ReadSettings(settings), settings
    end
    return allowedRanks
end

-- key is one of those in Permissions.LIST.
function Permissions.Can(name, key)
    local rank = RankOf(name)
    -- While the roster is still loading, don't hide anything. After that, an unknown
    -- name is someone who left the guild.
    if not rank then return not isComplete end
    return IsAlwaysAllowed(rank) or AllowedRanks()[key][rank] == true
end

-- True once the guild roster is loaded, so a rank check is a real answer.
function Permissions.IsReady()
    return isComplete
end

-- While the roster is unknown, everyone counts as a member.
function Permissions.IsMember(name)
    return not isComplete or RankOf(name) ~= nil
end

-- The exact name of a guild member typed in any case, or nil.
function Permissions.FindMember(text)
    if ranks[text] or text == ns.me then return text end
    for name in pairs(ranks) do
        if name:lower() == text:lower() then return name end
    end
end

function Permissions.IsOnline(name)
    return name == ns.me or online[name] == true
end

function Permissions.CanEdit()
    return MyRank() == GUILD_MASTER
end

-- The Management tab is only for officers, as set in the game's guild settings, and ranks
-- that can always do everything.
function Permissions.SeesManagement()
    local rank = MyRank()
    return rank ~= nil and (IsAlwaysAllowed(rank) or C_GuildInfo.IsGuildOfficer())
end

local function Save(allowed)
    local data = {}
    for _, permission in ipairs(Permissions.LIST) do
        local list = {}
        for rank = 2, MAX_RANKS do
            if allowed[permission.key][rank] then table.insert(list, rank) end
        end
        data[permission.short] = list
    end
    return Store.Put("G", ns.me .. "/settings", nil, data, ns.Now() + LIFETIME)
end

function Permissions.SetRank(rank, key, isAllowed)
    if not Permissions.CanEdit() then return end
    local allowed = ReadSettings(CurrentSettings())
    allowed[key][rank] = isAllowed or nil
    Save(allowed)
end

-- List of { rank, name, locked, can = { [key] = true or false } }. Locked ranks can
-- always do everything.
function Permissions.Ranks()
    local list, allowed = {}, AllowedRanks()
    for rank = 1, math.min(GuildControlGetNumRanks() or 0, MAX_RANKS) do
        local entry = {
            rank = rank, locked = IsAlwaysAllowed(rank), can = {},
            name = GuildControlGetRankName(rank) or ("Rank " .. rank),
        }
        for _, permission in ipairs(Permissions.LIST) do
            entry.can[permission.key] = entry.locked or allowed[permission.key][rank] == true
        end
        table.insert(list, entry)
    end
    return list
end

-- The names of the ranks that have a permission, such as "Guild Master, Officer".
function Permissions.Describe(key)
    local names = {}
    for _, entry in ipairs(Permissions.Ranks()) do
        if entry.can[key] then table.insert(names, entry.name) end
    end
    return table.concat(names, ", ")
end

function Permissions.Reset()
    ranks, online, isComplete = {}, {}, false
end

-- Reads the guild roster. Called whenever the game says it changed.
function Permissions.UpdateRoster()
    if not Store.IsOpen() or ns.Comm.IsLocked() then return end
    local total, found, present, known = GetNumGuildMembers() or 0, {}, {}, 0
    for index = 1, total do
        local name, _, rankIndex, _, _, _, _, _, isOnline = GetGuildRosterInfo(index)
        if ns.AnySecret(name, rankIndex, isOnline) then return end
        if name and rankIndex then
            found[ns.NormalizeName(name)] = rankIndex + 1
            if isOnline then present[ns.NormalizeName(name)] = true end
            known = known + 1
        end
    end
    if known == 0 then return end
    ranks, online = found, present
    -- If we can't find ourselves, names don't match up, so don't hide raids based on them.
    isComplete = known == total and found[ns.me] ~= nil

    -- Keep the guild master's settings from expiring.
    local settings = Permissions.CanEdit() and Store.GetLive(ns.me .. "/settings")
    if settings and settings.e < ns.Now() + RENEW_BELOW then
        Save(AllowedRanks())
    end
    ns.Fire("changed")
end

-- A post from someone without permission may mean they were just promoted.
ns.On("received", function(record)
    if record.x then return end
    local isRefused = record.k == "R" and not Permissions.Can(record.a, "raid")
        or record.k == "F" and not Permissions.Can(record.a, "profile")
        or record.k == "L" and not ns.Market.IsAllowed(record)
    if isRefused then
        C_GuildInfo.GuildRoster()
    end
end)
