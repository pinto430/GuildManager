-- Which guild ranks can create raids.
--
-- The guild master's choice is a shared record. Every member's addon checks each raid's
-- author against the guild roster, so a raid from someone without permission stays hidden
-- even if they changed their own copy of the addon.
-- Ranks are numbered as in the game's guild settings: 1 is the guild master.
local _, ns = ...

local Permissions = {}
ns.Permissions = Permissions

local Store = ns.Store

local GUILD_MASTER = 1
local MAX_RANKS = 10
local DEFAULT_RANKS = { [2] = true } -- until the guild master chooses
-- Ranks that can always create raids, by name: lower case, with - for spaces.
local ALWAYS_ALLOWED = { ["fire-rabbit"] = true }
local LIFETIME = 365 * ns.DAY
local RENEW_BELOW = 300 * ns.DAY

local ranks = {} -- [name] = rank number
local online = {} -- [name] = true
local isComplete = false -- true once every member is known, ourselves included

-- Settings contents: cr list of ranks that can create raids.
Store.DefineKind("G", false, function(data)
    if type(data.cr) ~= "table" then return nil end
    local clean, seen = { cr = {} }, {}
    for index = 1, MAX_RANKS do
        local rank = ns.CleanInteger(data.cr[index], 1, MAX_RANKS)
        if rank and rank ~= GUILD_MASTER and not seen[rank] then
            seen[rank] = true
            table.insert(clean.cr, rank)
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
    local newest
    for _, record in ipairs(Store.List("G")) do
        local rank = RankOf(record.a)
        -- Former guild masters may have left settings behind.
        if rank == GUILD_MASTER or (not rank and not isComplete) then
            if not newest or record.r > newest.r then newest = record end
        end
    end
    return newest
end

-- [rank] = true, as chosen by the guild master. Ranks that are always allowed aren't listed.
function Permissions.AllowedRanks()
    local settings = CurrentSettings()
    if not settings then return DEFAULT_RANKS end
    local allowed = {}
    for _, rank in ipairs(settings.d.cr) do allowed[rank] = true end
    return allowed
end

function Permissions.CanCreateRaids(name)
    local rank = RankOf(name)
    -- While the roster is still loading, don't hide anything. After that, an unknown
    -- name is someone who left the guild.
    if not rank then return not isComplete end
    return IsAlwaysAllowed(rank) or Permissions.AllowedRanks()[rank] == true
end

-- True once the guild roster is loaded, so a rank check is a real answer.
function Permissions.IsReady()
    return isComplete
end

-- While the roster is unknown, everyone counts as a member.
function Permissions.IsMember(name)
    return not isComplete or RankOf(name) ~= nil
end

function Permissions.IsOnline(name)
    return name == ns.me or online[name] == true
end

function Permissions.CanEdit()
    return MyRank() == GUILD_MASTER
end

local function Save(allowed)
    local list = {}
    for rank = 2, MAX_RANKS do
        if allowed[rank] then table.insert(list, rank) end
    end
    return Store.Put("G", ns.me .. "/settings", nil, { cr = list }, ns.Now() + LIFETIME)
end

function Permissions.SetRank(rank, isAllowed)
    if not Permissions.CanEdit() then return end
    local allowed = {}
    for other in pairs(Permissions.AllowedRanks()) do allowed[other] = true end
    allowed[rank] = isAllowed or nil
    Save(allowed)
end

-- List of { rank, name, allowed, locked }. Locked ranks are always allowed.
function Permissions.Ranks()
    local list, allowed = {}, Permissions.AllowedRanks()
    for rank = 1, math.min(GuildControlGetNumRanks() or 0, MAX_RANKS) do
        local locked = IsAlwaysAllowed(rank)
        table.insert(list, {
            rank = rank,
            locked = locked,
            name = GuildControlGetRankName(rank) or ("Rank " .. rank),
            allowed = locked or allowed[rank] == true,
        })
    end
    return list
end

function Permissions.Describe()
    local names = {}
    for _, entry in ipairs(Permissions.Ranks()) do
        if entry.allowed then table.insert(names, entry.name) end
    end
    return names[1] and "Raids are created by: " .. table.concat(names, ", ") or ""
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
        if issecretvalue(name) or issecretvalue(rankIndex) or issecretvalue(isOnline) then return end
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
    local settings = Permissions.CanEdit() and Store.Get(ns.me .. "/settings")
    if settings and not settings.x and settings.e < ns.Now() + RENEW_BELOW then
        Save(Permissions.AllowedRanks())
    end
    ns.Fire("changed")
end

-- A raid from someone without permission may mean they were just promoted.
ns.On("received", function(record)
    if record.k == "R" and not record.x and not Permissions.CanCreateRaids(record.a) then
        C_GuildInfo.GuildRoster()
    end
end)
