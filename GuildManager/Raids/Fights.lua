-- Stats of raid boss fights: who did how much, for comparing pulls.
--
-- Addons can't see combat events. The game's own damage meter counts them, and lets addons
-- read the totals once combat is over. They are copied then, because the meter forgets them.
-- Everything here stays on this computer; it isn't shared with the guild.
local _, ns = ...

local Fights = {}
ns.Fights = Fights

local MAX_FIGHTS = 150
local MAX_SPELLS = 5 -- per player, for damage and for healing
local READ_DELAY, RETRY_DELAY = 2, 5
local GIVE_UP_MISSING = 30 -- the meter has no such fight
local GIVE_UP = 15 * 60 -- its numbers stay hidden

-- What can be compared. meter is the name of the game's list.
Fights.METRICS = {
    { key = "d", name = "Damage", meter = "DamageDone", isRate = true },
    { key = "h", name = "Healing", meter = "HealingDone", isRate = true },
    { key = "t", name = "Damage taken", meter = "DamageTaken", isRate = true },
    { key = "x", name = "Deaths", meter = "Deaths" },
    { key = "i", name = "Interrupts", meter = "Interrupts" },
    { key = "s", name = "Dispels", meter = "Dispels" },
}
local metrics = {}
for _, metric in ipairs(Fights.METRICS) do metrics[metric.key] = metric end

local function AnySecret(...)
    for index = 1, select("#", ...) do
        if issecretvalue((select(index, ...))) then return true end
    end
    return false
end

-- Saved fights, oldest first:
--   { e encounter ID, n boss, z raid, at time it ended, k true for a kill, l length in seconds,
--     p players { n name, c class, one number per metric key,
--       ds and hs most used damage and healing spells as "spell ID:amount ..." } }
-- p is empty if the meter had no numbers.
local function Saved()
    ns.db.fights = ns.db.fights or {}
    return ns.db.fights
end

-- Reading ------------------------------------------------------------------------------

-- All fights, newest first.
function Fights.List()
    local list, saved = {}, Saved()
    for index = #saved, 1, -1 do table.insert(list, saved[index]) end
    return list
end

function Fights.Metric(key)
    return metrics[key]
end

function Fights.Remove(fight)
    for index, other in ipairs(Saved()) do
        if other == fight then
            table.remove(Saved(), index)
            break
        end
    end
    ns.Fire("changed")
end

function Fights.Total(fight, key)
    local total = 0
    for _, player in ipairs(fight.p) do total = total + (player[key] or 0) end
    return total
end

function Fights.PerSecond(fight, amount)
    return amount / math.max(1, fight.l)
end

-- The highest amount per second on a kill of the same boss, by anyone of a class or by one
-- player. Returns the amount, who and in which fight, or nil.
function Fights.Best(fight, key, class, name)
    local best, who, where
    for _, other in ipairs(Saved()) do
        if other.k and other.e == fight.e then
            for _, player in ipairs(other.p) do
                if player[key] and (not class or player.c == class) and (not name or player.n == name) then
                    local rate = Fights.PerSecond(other, player[key])
                    if rate > 0 and (not best or rate > best) then best, who, where = rate, player.n, other end
                end
            end
        end
    end
    return best, who, where
end

-- One row per player with something to show, highest first:
--   { rank, player, value, rate per second, share of the total 0-1, ofBest 0-1 or more }
-- rate and ofBest are nil for things that are only counted. ofBest compares with the best of
-- the same class on a kill, and is above 1 for a wipe that went better.
function Fights.Table(fight, key)
    local rows, total, best = {}, Fights.Total(fight, key), {}
    local compares = key == "d" or key == "h"
    for _, player in ipairs(fight.p) do
        local value = player[key] or 0
        if value > 0 then
            local row = { player = player, value = value, share = value / total }
            if metrics[key].isRate then row.rate = Fights.PerSecond(fight, value) end
            if compares and player.c then
                if best[player.c] == nil then best[player.c] = Fights.Best(fight, key, player.c) or false end
                row.ofBest = best[player.c] and row.rate / best[player.c] or nil
            end
            table.insert(rows, row)
        end
    end
    table.sort(rows, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return a.player.n < b.player.n
    end)
    for index, row in ipairs(rows) do row.rank = index end
    return rows
end

-- A player's most used spells for damage or healing, as { id, amount }, highest first.
function Fights.Spells(player, key)
    local list = {}
    for id, amount in (player[key .. "s"] or ""):gmatch("(%d+):(%d+)") do
        table.insert(list, { id = tonumber(id), amount = tonumber(amount) })
    end
    return list
end

-- A fight as comma-separated text for a spreadsheet.
function Fights.Export(fight)
    local lines = {
        ns.CsvLine("Boss", "Raid", "Ended", "Result", "Seconds"),
        ns.CsvLine(fight.n, fight.z, date("%Y-%m-%d %H:%M", fight.at), fight.k and "Kill" or "Wipe", fight.l),
        "",
    }
    local cells = { "Player", "Class" }
    for _, metric in ipairs(Fights.METRICS) do
        table.insert(cells, metric.name)
        if metric.isRate then table.insert(cells, metric.name .. " per second") end
    end
    table.insert(lines, ns.CsvLine(unpack(cells)))
    for _, player in ipairs(fight.p) do
        cells = { player.n, player.c or "" }
        for _, metric in ipairs(Fights.METRICS) do
            local value = player[metric.key] or 0
            table.insert(cells, value)
            if metric.isRate then table.insert(cells, ("%.1f"):format(Fights.PerSecond(fight, value))) end
        end
        table.insert(lines, ns.CsvLine(unpack(cells)))
    end
    return table.concat(lines, "\n")
end

-- Why no stats can be recorded: "off" if the meter is turned off, "unavailable", or nil.
function Fights.MeterProblem()
    if not C_DamageMeter.IsDamageMeterAvailable() then return "unavailable" end
    return not C_CVar.GetCVarBool("damageMeterEnabled") and "off" or nil
end

-- Recording ----------------------------------------------------------------------------

local current -- the fight going on: { e, startedAt, session }
local pending = {} -- ended, but not read yet

-- Group members by GUID, because the meter may shorten names.
local function Roster()
    local roster = {}
    for index = 1, GetNumGroupMembers() do
        local unit = "raid" .. index
        local name, guid, _, class = ns.UnitFullName(unit), UnitGUID(unit), UnitClass(unit)
        if name and not AnySecret(guid, class) and guid then
            roster[guid] = { n = guid == UnitGUID("player") and ns.me or name, c = class }
        end
    end
    return roster
end

-- The meter's session for a fight: the one it was updating meanwhile, or else one with the
-- boss's name or about the same length.
local function FindSession(fight)
    local best, bestScore
    for _, session in ipairs(C_DamageMeter.GetAvailableCombatSessions()) do
        local id, name, length = session.sessionID, session.name, session.durationSeconds
        if not issecretvalue(id) then
            if id == fight.session then return id end
            local isNamed = not issecretvalue(name) and name and name:find(fight.n, 1, true) ~= nil
            local difference = fight.length and length and not issecretvalue(length)
                and math.abs(length - fight.length) or nil
            local isSimilar = difference and difference <= math.max(10, fight.length * 0.2)
            if isSimilar or isNamed and not difference then
                local score = (difference or 1000) - (isNamed and 10000 or 0)
                if not bestScore or score <= bestScore then best, bestScore = id, score end
            end
        end
    end
    return best
end

-- The most used spells of a player, packed.
local function ReadSpells(sessionID, kind, guid)
    local source = C_DamageMeter.GetCombatSessionSourceFromID(sessionID, kind, guid)
    if not source or issecretvalue(source) then return nil end
    local amounts, ids, parts = {}, {}, {}
    for _, spell in ipairs(source.combatSpells) do
        local id, amount = spell.spellID, spell.totalAmount
        if AnySecret(id, amount) then return nil end
        if amount > 0 then
            if not amounts[id] then table.insert(ids, id) end
            amounts[id] = (amounts[id] or 0) + amount
        end
    end
    table.sort(ids, function(a, b)
        if amounts[a] ~= amounts[b] then return amounts[a] > amounts[b] end
        return a < b
    end)
    for index = 1, math.min(#ids, MAX_SPELLS) do
        table.insert(parts, ("%d:%.0f"):format(ids[index], amounts[ids[index]]))
    end
    return parts[1] and table.concat(parts, " ") or nil
end

-- Copies the players of a session. Returns nil while the game still hides the numbers, or the
-- list and the length of the session.
local function ReadPlayers(fight, sessionID)
    local players, byGUID, length = {}, {}, nil
    for _, metric in ipairs(Fights.METRICS) do
        local session = C_DamageMeter.GetCombatSessionFromID(sessionID, Enum.DamageMeterType[metric.meter])
        if issecretvalue(session) or not session or issecretvalue(session.combatSources) then return nil end
        if not issecretvalue(session.durationSeconds) then length = length or session.durationSeconds end
        for _, source in ipairs(session.combatSources) do
            local guid, amount, class = source.sourceGUID, source.totalAmount, source.classFilename
            if AnySecret(amount, class) then return nil end
            if not issecretvalue(guid) and guid then
                local member = fight.roster[guid]
                -- Someone who left before the end isn't in the roster. Creatures have no class.
                if not member and class and class ~= "" and not issecretvalue(source.name) then
                    member = { n = ns.CleanText(source.name, 80), c = class }
                end
                if member then
                    local player = byGUID[guid]
                    if not player then
                        player = { n = member.n, c = member.c }
                        byGUID[guid] = player
                        table.insert(players, player)
                    end
                    -- The list of deaths has one line per death.
                    local value = metric.key == "x" and 1 or math.floor(amount + 0.5)
                    player[metric.key] = (player[metric.key] or 0) + value
                end
            end
        end
    end
    for guid, player in pairs(byGUID) do
        if player.d then player.ds = ReadSpells(sessionID, Enum.DamageMeterType.DamageDone, guid) end
        if player.h then player.hs = ReadSpells(sessionID, Enum.DamageMeterType.HealingDone, guid) end
    end
    table.sort(players, function(a, b) return a.n < b.n end)
    return players, length
end

-- Makes room by dropping the oldest wipe, or the oldest kill if there are no wipes.
local function Trim(saved)
    while #saved > MAX_FIGHTS do
        local oldest = 1
        for index, fight in ipairs(saved) do
            if not fight.k then
                oldest = index
                break
            end
        end
        table.remove(saved, oldest)
    end
end

local function Save(fight, players, length)
    local saved = Saved()
    table.insert(saved, {
        e = fight.e, n = fight.n, z = fight.z, at = fight.at, k = fight.k or nil,
        l = math.max(1, math.floor((length or fight.length or 0) + 0.5)), p = players,
    })
    Trim(saved)
    ns.Fire("changed")
end

local function ReadPending()
    if not pending[1] then return end
    if not InCombatLockdown() then
        local waiting = {}
        for _, fight in ipairs(pending) do
            fight.triedAt = fight.triedAt or GetTime()
            local sessionID, players, length = FindSession(fight), nil, nil
            if sessionID then players, length = ReadPlayers(fight, sessionID) end
            if players then
                Save(fight, players, length)
            elseif GetTime() - fight.triedAt > (sessionID and GIVE_UP or GIVE_UP_MISSING) then
                Save(fight, {}, nil)
            else
                table.insert(waiting, fight)
            end
        end
        pending = waiting
    end
    if pending[1] then ns.Soon(RETRY_DELAY, ReadPending) end
end

local handlers = {}

function handlers.ENCOUNTER_START(encounterID)
    current = nil
    if AnySecret(encounterID) or not ns.db.recordFights or not ns.History.RaidHere() then return end
    current = { e = encounterID, startedAt = GetTime() }
end

function handlers.DAMAGE_METER_COMBAT_SESSION_UPDATED(_, sessionID)
    -- 0 is the overall session
    if current and not issecretvalue(sessionID) and sessionID ~= 0 then current.session = sessionID end
end

function handlers.ENCOUNTER_END(encounterID, name, _, _, success)
    local started = current
    current = nil
    if AnySecret(encounterID, name, success) or not ns.db.recordFights then return end
    local _, raid = ns.History.RaidHere()
    if not raid then return end
    if started and started.e ~= encounterID then started = nil end
    table.insert(pending, {
        e = encounterID, n = name, z = raid, at = ns.Now(), k = success == 1,
        length = started and GetTime() - started.startedAt, session = started and started.session,
        roster = Roster(),
    })
    ns.Soon(READ_DELAY, ReadPending)
end

function handlers.PLAYER_REGEN_ENABLED()
    if pending[1] then ns.Soon(READ_DELAY, ReadPending) end
end

local events = CreateFrame("Frame")
for event in pairs(handlers) do events:RegisterEvent(event) end
events:SetScript("OnEvent", function(_, event, ...)
    if ns.me then handlers[event](...) end
end)
