-- Stats of fights in raids and dungeons: who did how much, for comparing pulls and runs. If the player
-- wants, also their own stats of fights in the open world.
--
-- Addons can't see combat events. The game's own damage meter counts them, and lets addons
-- read the totals once combat is over. They are copied then, because the meter forgets them.
-- Everything here stays on this computer; it isn't shared with the guild.
local _, ns = ...

local Fights = {}
ns.Fights = Fights

local MAX_FIGHTS = 150 -- of each kind, such as raids
local DUNGEON_SIZE = 5 -- players in a regular group
local MAX_SPELLS = 5 -- per player and kind of number
local MAX_LISTED = 20 -- spells that hurt the group, and enemies, per fight
local MAX_ATTACKERS = 40 -- per enemy
local MAX_HITS = 5 -- per death
Fights.MAX_DEATHS = 10 -- per fight
local READ_DELAY, RETRY_DELAY = 2, 5
local GIVE_UP_MISSING = 30 -- the meter has no such fight
local GIVE_UP = 15 * 60 -- its numbers stay hidden
local QUIET_TIME = 4 -- a trash fight is over once the meter hasn't changed it for this long
-- A fight this long after the last one in the same place starts a new run.
local RUN_GAP = { raid = 6 * 60 * 60, party = 2 * 60 * 60, world = 60 * 60 }
local WORLD = { type = "world", map = 0, name = "Open world", difficulty = 0, difficultyName = "" }

-- What can be compared. meter is the name of the game's list. isRate is also what has spells.
Fights.METRICS = {
    { key = "d", name = "Damage", meter = "DamageDone", isRate = true },
    { key = "h", name = "Healing", meter = "HealingDone", isRate = true },
    { key = "a", name = "Absorbs", meter = "Absorbs", isRate = true },
    { key = "t", name = "Damage taken", meter = "DamageTaken", isRate = true },
    { key = "o", name = "Avoidable damage", meter = "AvoidableDamageTaken", isRate = true },
    { key = "x", name = "Deaths", meter = "Deaths" },
    { key = "i", name = "Interrupts", meter = "Interrupts" },
    { key = "s", name = "Dispels", meter = "Dispels" },
}
local metrics = {}
for _, metric in ipairs(Fights.METRICS) do metrics[metric.key] = metric end

local AnySecret = ns.AnySecret

-- Saved fights, oldest first:
--   { e encounter ID, n boss, z place, at time it ended, k true for a kill, l length in seconds,
--     d true for a dungeon, o true for the open world, v and vn number and name of the difficulty,
--     run number of the run, s size of the group (since 0.7.0),
--     p players { n name, c class, one number per metric key,
--       ds, hs, as, ts, os top spells of the metric before the s, as "spell ID:amount ..." },
--     w spells that hurt the group { i spell ID, a amount, u enemy or "" for several, o true if avoidable },
--     g enemies { n name, a damage they took, p top attackers { n name, c class, a amount } },
--     y first deaths { n name, c class, t seconds into the fight,
--       h last hits, the deadly one first { n spell, u enemy, a amount, b seconds before death, l health in % } },
--     log what LogData read of it, if the player added that }
-- p is empty if the meter had no numbers, and w, g and y are nil. All fights of a run without a boss are
-- added up in one with tr = true, which has no top spells, top attackers or times of death.
-- Those of the open world have no e and k, are named after the enemy, and p is only the player.
-- The first 0.6.0 saved only raid bosses, without d, v, vn and run.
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

-- How many players were there. Trash of older versions doesn't tell, as it also lists those who were replaced.
local function Size(fight)
    return fight.s or not fight.tr and #fight.p or 0
end

-- What a fight or run is: "raid" for what the game calls one, "large" for a dungeon with a larger group, "dungeon" or
-- "world". The game calls Upper Blackrock Spire a dungeon for 5, also with 10 players in it, so the group decides.
local function Kind(fight, size)
    if fight.o then return "world" end
    return not fight.d and "raid" or size > DUNGEON_SIZE and "large" or "dungeon"
end

-- Fights grouped by run, newest first: { id, z, d, o, vn, at, size, kind, fights, kills, wipes }. Fights are in the
-- order they happened, with trash last. filter: "all" or a kind, see Kind.
function Fights.Runs(filter)
    local all, runs, byId, last = {}, {}, {}, nil
    for _, fight in ipairs(Saved()) do
        local id = fight.run
        if not id then -- saved by the first 0.6.0
            local isSame = last and last.z == fight.z and fight.at - last.at < RUN_GAP.raid
            id = isSame and last.id or fight.at
        end
        local run = byId[id]
        if not run then
            run = {
                id = id, z = fight.z, d = fight.d, o = fight.o, vn = fight.vn, at = 0, size = 0,
                fights = {}, kills = 0, wipes = 0,
            }
            byId[id] = run
            table.insert(all, run)
        end
        table.insert(run.fights, fight)
        run.at, run.size = math.max(run.at, fight.at), math.max(run.size, Size(fight))
        if fight.k then run.kills = run.kills + 1 elseif fight.e then run.wipes = run.wipes + 1 end
        if not fight.run then last = run end
    end
    for _, run in ipairs(all) do
        run.kind = Kind(run, run.size)
        if filter == "all" or filter == run.kind then table.insert(runs, run) end
        table.sort(run.fights, function(a, b)
            if a.tr ~= b.tr then return b.tr == true end
            return a.at < b.at
        end)
    end
    table.sort(runs, function(a, b)
        if a.at ~= b.at then return a.at > b.at end
        return a.id > b.id
    end)
    return runs
end

-- The run of a raid by its name and the times of its first and last kill, or nil.
function Fights.RunDuring(name, start, finish)
    for _, run in ipairs(Fights.Runs("all")) do
        for _, fight in ipairs(run.z == name and run.fights or {}) do
            if fight.at >= start - 60 and fight.at <= finish + 60 then return run end
        end
    end
end

-- Adds the numbers of players to those of a fight.
local function AddPlayers(fight, players)
    local byName = {}
    for _, player in ipairs(fight.p) do byName[player.n] = player end
    for _, player in ipairs(players) do
        local sum = byName[player.n]
        if not sum then
            sum = { n = player.n, c = player.c }
            byName[player.n] = sum
            table.insert(fight.p, sum)
        end
        for key in pairs(metrics) do
            if player[key] then sum[key] = (sum[key] or 0) + player[key] end
        end
    end
end

local function ByAmount(a, b)
    if a.a ~= b.a then return a.a > b.a end
    return (a.n or a.i) < (b.n or b.i)
end

-- Adds spells or enemies to a list, in which each value of a field stands once. Highest amount first.
local function AddEntries(list, entries, field)
    list = list or {}
    local byField = {}
    for _, entry in ipairs(list) do byField[entry[field]] = entry end
    for _, entry in ipairs(entries or {}) do
        local sum = byField[entry[field]]
        if not sum then
            sum = { i = entry.i, n = entry.n, u = entry.u, a = 0 }
            byField[entry[field]] = sum
            table.insert(list, sum)
        end
        sum.a, sum.o = sum.a + entry.a, sum.o or entry.o
        if sum.u ~= entry.u then sum.u = "" end
    end
    table.sort(list, ByAmount)
    return list
end

local function Cut(list, count)
    for index = #list, count + 1, -1 do list[index] = nil end
    return list
end

-- Everything in a run added up, as if it were one fight. Its length is the time in combat.
-- Its deaths also have f, the fight they were in, and so do its missed interrupts in m. m is nil if none of its
-- fights has log data with them.
function Fights.Whole(run)
    local whole = {
        n = "Whole run", z = run.z, d = run.d, o = run.o, at = run.at,
        l = 0, p = {}, y = {}, isWhole = true,
    }
    for _, fight in ipairs(run.fights) do
        whole.l = whole.l + fight.l
        AddPlayers(whole, fight.p)
        whole.w = AddEntries(whole.w, fight.w, "i")
        whole.g = AddEntries(whole.g, fight.g, "n")
        for _, death in ipairs(fight.y or {}) do
            table.insert(whole.y, { n = death.n, c = death.c, t = death.t, h = death.h, f = fight })
        end
        for _, try in ipairs(fight.log and fight.log.m or {}) do
            whole.m = whole.m or {}
            table.insert(whole.m, { n = try.n, s = try.s, e = try.e, r = try.r, t = try.t, f = fight })
        end
        if fight.log and fight.log.m then whole.m = whole.m or {} end
    end
    return whole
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

function Fights.RemoveRun(run)
    local isGone = {}
    for _, fight in ipairs(run.fights) do isGone[fight] = true end
    local saved = Saved()
    for index = #saved, 1, -1 do
        if isGone[saved[index]] then table.remove(saved, index) end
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

-- The highest amount per second on a kill of the same boss at the same difficulty, by anyone of a class or by one
-- player. Returns the amount, who and in which fight, or nil.
function Fights.Best(fight, key, class, name)
    local best, who, where
    for _, other in ipairs(Saved()) do
        if other.k and other.e == fight.e and (not fight.v or not other.v or fight.v == other.v) then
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

-- Rows like those of Table for the entries of a list. total is what they are a share of.
local function Rows(fight, entries, total)
    local sum, rows = 0, {}
    for _, entry in ipairs(entries or {}) do sum = sum + entry.a end
    total = math.max(total, sum)
    for index, entry in ipairs(entries or {}) do
        local value = entry.a
        rows[index] = { rank = index, value = value, rate = Fights.PerSecond(fight, value), share = value / total }
    end
    return rows
end

-- What hurt the group, as rows { rank, spell, value, rate, share }. spell is an entry of w.
function Fights.Hurt(fight)
    local rows = Rows(fight, fight.w, Fights.Total(fight, "t"))
    for index, row in ipairs(rows) do row.spell = fight.w[index] end
    return rows
end

-- Damage by target, as rows { rank, enemy, value, rate, share }. enemy is an entry of g.
function Fights.Targets(fight)
    local rows = Rows(fight, fight.g, 0)
    for index, row in ipairs(rows) do row.enemy = fight.g[index] end
    return rows
end

-- A player's damage by target, most first, as { enemy, amount }. Empty if there was only one enemy.
function Fights.Split(fight, player)
    local list = {}
    for _, enemy in ipairs(fight.g and fight.g[2] and fight.g or {}) do
        for _, attacker in ipairs(enemy.p or {}) do
            if attacker.n == player.n then table.insert(list, { enemy = enemy.n, amount = attacker.a }) end
        end
    end
    table.sort(list, function(a, b)
        if a.amount ~= b.amount then return a.amount > b.amount end
        return a.enemy < b.enemy
    end)
    return list
end

-- Deaths in the order they happened, as rows { rank, death }. death is an entry of y.
function Fights.Deaths(fight)
    local rows = {}
    for index, death in ipairs(fight.y or {}) do rows[index] = { rank = index, death = death } end
    return rows
end

-- Missed interrupts from the combat log, as rows { rank, try }. try is as in LogData, with c, the player's class.
-- Returns nil if the log data has none of them, which isn't the same as an empty list.
function Fights.Missed(fight)
    local tries, classes, rows = fight.m or fight.log and fight.log.m, {}, {}
    if not tries then return nil end
    for _, player in ipairs(fight.p) do classes[player.n] = player.c end
    for index, try in ipairs(tries) do
        rows[index] = { rank = index, try = {
            n = try.n, c = classes[try.n], s = try.s, e = try.e, r = try.r, t = try.t, f = try.f } }
    end
    return rows
end

function Fights.SpellName(id)
    local name = C_Spell.GetSpellName(id)
    return name and not issecretvalue(name) and name ~= "" and name or "Spell " .. id
end

-- A player's top spells for a metric, as { id, amount }, highest first.
function Fights.Spells(player, key)
    local list = {}
    for id, amount in (player[key .. "s"] or ""):gmatch("(%d+):(%d+)") do
        table.insert(list, { id = tonumber(id), amount = tonumber(amount) })
    end
    return list
end

-- A fight as comma-separated text for a spreadsheet.
function Fights.Export(fight)
    local result = fight.e and (fight.k and "Kill" or "Wipe") or ""
    local lines = {
        ns.CsvLine("Fight", "Place", "Ended", "Result", "Seconds in combat"),
        ns.CsvLine(fight.n, fight.z, date("%Y-%m-%d %H:%M", fight.at), result, fight.l),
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
    local function AddSection(rows, ...)
        if not rows[1] then return end
        table.insert(lines, "")
        table.insert(lines, ns.CsvLine(...))
    end
    local rows = Fights.Targets(fight)
    AddSection(rows, "Enemy", "Damage by the group")
    for _, row in ipairs(rows) do table.insert(lines, ns.CsvLine(row.enemy.n, row.value)) end
    rows = Fights.Hurt(fight)
    AddSection(rows, "Spell that hurt the group", "From", "Damage", "Avoidable")
    for _, row in ipairs(rows) do
        local spell = row.spell
        table.insert(lines, ns.CsvLine(Fights.SpellName(spell.i), spell.u == "" and "Several enemies" or spell.u or "",
            spell.a, spell.o and "Yes" or ""))
    end
    rows = Fights.Deaths(fight)
    AddSection(rows, "Death", "Fight", "Seconds into the fight", "Killed by", "From", "Damage")
    for _, row in ipairs(rows) do
        local death = row.death
        local hit = death.h[1] or {}
        table.insert(lines, ns.CsvLine(death.n, (death.f or fight).n, death.t or "", hit.n or "", hit.u or "",
            hit.a or ""))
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
local trash = {} -- [meter's session ID] = { here, run, startedAt, updatedAt, triedAt } of fights without a boss
local copied = {} -- [meter's session ID] = true once read

-- The number of the run a fight in this place belongs to. A boss that was already killed means the
-- group started over.
local function RunFor(here, encounterID)
    local slot = here == WORLD and "worldRun" or "fightRun" -- a fight outside doesn't end a dungeon
    local run, now = ns.db[slot], ns.Now()
    if not run or run.isOver or run.map ~= here.map or run.difficulty ~= here.difficulty
        or run.guid ~= UnitGUID("player") or now - run.last > RUN_GAP[here.type]
        or encounterID and run.killed[encounterID] then
        -- Never the number of another run, even if both start in the same second.
        run = {
            id = math.max(now, ns.db.fightRun and ns.db.fightRun.id + 1 or 0,
                ns.db.worldRun and ns.db.worldRun.id + 1 or 0), map = here.map, difficulty = here.difficulty,
            guid = UnitGUID("player"), killed = {},
        }
        ns.db[slot] = run
    end
    run.last = now
    return run
end

-- The next fight starts a new run, also in the same place.
function Fights.StartNewRun()
    if ns.db.fightRun then ns.db.fightRun.isOver = true end
    if ns.db.worldRun then ns.db.worldRun.isOver = true end
end

-- Group members by GUID, because the meter may shorten names.
local function Roster()
    local roster, units = {}, { "player" }
    local isRaid = IsInRaid()
    for index = 1, isRaid and GetNumGroupMembers() or GetNumGroupMembers() - 1 do
        units[isRaid and index or index + 1] = (isRaid and "raid" or "party") .. index
    end
    for _, unit in ipairs(units) do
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

-- The spells of one line in a list of the game, as { i spell ID, a amount, u the unit at the other end, c its
-- class, o true if avoidable }. The other end is the enemy for damage taken, and the attacker for
-- an enemy. Empty if the game hides them.
local function ReadSpells(sessionID, meter, source)
    local spells, guid, creature = {}, source.sourceGUID, source.sourceCreatureID
    if AnySecret(guid, creature) or not guid and not creature then return spells end
    local details = C_DamageMeter.GetCombatSessionSourceFromID(sessionID, Enum.DamageMeterType[meter], guid, creature)
    if issecretvalue(details) or not details or issecretvalue(details.combatSpells) then return spells end
    for _, spell in ipairs(details.combatSpells) do
        local id, amount, avoidable = spell.spellID, spell.totalAmount, spell.isAvoidable
        local unit = spell.combatSpellDetails
        if not AnySecret(id, amount) and amount > 0 then
            local name, class
            if not issecretvalue(unit) and unit then name, class = unit.unitName, unit.unitClassFilename end
            if AnySecret(name, class) then name, class = nil, nil end
            name = ns.CleanText(name, 80)
            table.insert(spells, {
                i = id, a = math.floor(amount + 0.5), u = name ~= "" and name or nil, c = class ~= "" and class or nil,
                o = not issecretvalue(avoidable) and avoidable or nil,
            })
        end
    end
    return spells
end

local function PackSpells(spells)
    local parts = {}
    for index, spell in ipairs(Cut(AddEntries(nil, spells, "i"), MAX_SPELLS)) do
        parts[index] = ("%d:%.0f"):format(spell.i, spell.a)
    end
    return parts[1] and table.concat(parts, " ") or nil
end

-- Damage by target. The game's list has a line per enemy, or per kind of enemy.
local function ReadEnemies(sessionID)
    local session = C_DamageMeter.GetCombatSessionFromID(sessionID, Enum.DamageMeterType.EnemyDamageTaken)
    if issecretvalue(session) or not session or issecretvalue(session.combatSources) then return nil end
    local enemies, attacks = {}, {}
    for _, source in ipairs(session.combatSources) do
        local name, amount = source.name, source.totalAmount
        if not AnySecret(name, amount) and name and amount > 0 then
            name = ns.CleanText(name, 80)
            table.insert(enemies, { n = name, a = math.floor(amount + 0.5) })
            attacks[name] = attacks[name] or {}
            for _, spell in ipairs(ReadSpells(sessionID, "EnemyDamageTaken", source)) do
                if spell.u then table.insert(attacks[name], { n = spell.u, c = spell.c, a = spell.a }) end
            end
        end
    end
    enemies = Cut(AddEntries(nil, enemies, "n"), MAX_LISTED)
    for _, enemy in ipairs(enemies) do
        local classes = {}
        for _, attack in ipairs(attacks[enemy.n]) do classes[attack.n] = attack.c end
        enemy.p = Cut(AddEntries(nil, attacks[enemy.n], "n"), MAX_ATTACKERS)
        for _, attacker in ipairs(enemy.p) do attacker.c = classes[attacker.n] end
    end
    return enemies
end

-- The last hits before a death, the deadly one first, from the game's death recap.
local function ReadHits(recapID)
    local hits = {}
    if AnySecret(recapID) or not recapID or recapID == 0 then return hits end
    local events, health = C_DeathRecap.GetRecapEvents(recapID), C_DeathRecap.GetRecapMaxHealth(recapID)
    if issecretvalue(events) or not events then return hits end
    local diedAt = events[1] and events[1].timestamp
    if issecretvalue(diedAt) then diedAt = nil end
    for index = 1, math.min(#events, MAX_HITS) do
        local event = events[index]
        local kind, name, amount = event.event, event.spellName, event.amount
        local left, at, caster = event.currentHP, event.timestamp, event.sourceName
        if AnySecret(kind, name, amount) then break end
        if kind == "SWING_DAMAGE" then
            name = "Melee"
        elseif kind == "ENVIRONMENTAL_DAMAGE" and not issecretvalue(event.environmentalType) then
            name = _G["ACTION_ENVIRONMENTAL_DAMAGE_" .. tostring(event.environmentalType):upper()]
        end
        caster = not AnySecret(caster, event.hideCaster) and not event.hideCaster and ns.CleanText(caster, 80) or ""
        local before = not issecretvalue(at) and diedAt and at and math.max(0, diedAt - at)
        local isHealthKnown = not AnySecret(left, health) and left and health and health > 0
        table.insert(hits, {
            n = name and ns.CleanText(name, 80) or "Unknown", u = caster ~= "" and caster or nil,
            a = amount and math.floor(amount + 0.5) or nil,
            b = before and math.floor(before * 10 + 0.5) / 10 or nil,
            l = isHealthKnown and math.floor(100 * left / health) or nil,
        })
    end
    return hits
end

-- The game's meter lists a hunter's Feign Death as a death. Nothing in the list tells them apart, so this
-- remembers when hunters of the group were seen feigning.
local feigned = {} -- [GUID] = { isNow, times }
local MAX_FEIGNS = 100
local FEIGN_MARGIN = 2 -- seconds a fight's start and end may be off

local function WatchFeign(unit)
    if issecretvalue(unit) or not unit then return end
    local guid, _, class = UnitGUID(unit), UnitClass(unit)
    if AnySecret(guid, class) or not guid or class ~= "HUNTER" then return end
    local isNow = UnitIsFeignDeath(unit)
    if issecretvalue(isNow) then return end
    local seen = feigned[guid] or { times = {} }
    if isNow and not seen.isNow then
        table.insert(seen.times, GetTime())
        if #seen.times > MAX_FEIGNS then table.remove(seen.times, 1) end
    end
    seen.isNow, feigned[guid] = isNow, seen
end

local function CountFeigns(guid, from, to)
    local count = 0
    for _, time in ipairs(from and to and feigned[guid] and feigned[guid].times or {}) do
        if time >= from - FEIGN_MARGIN and time <= to + FEIGN_MARGIN then count = count + 1 end
    end
    return count
end

-- The share of health the last hit before a death left, or nil if it isn't known.
local function HealthLeft(recapID)
    if AnySecret(recapID) or not recapID or recapID == 0 then return nil end
    local events, health = C_DeathRecap.GetRecapEvents(recapID), C_DeathRecap.GetRecapMaxHealth(recapID)
    local last = not issecretvalue(events) and events and events[1]
    if not last or AnySecret(last.currentHP, last.amount, health) then return nil end
    if not last.currentHP or not last.amount or not health or health <= 0 then return nil end
    return (last.currentHP - last.amount) / health
end

-- Takes a hunter's feigned deaths out of a list of deaths: those with at least half the health left, and as
-- many as were seen during the fight. A death by a hit that took all the health stays, and so does any in doubt.
local function DropFeigned(deaths, from, to)
    local byHunter = {}
    for _, death in ipairs(deaths) do
        if death.c == "HUNTER" then
            death.left = HealthLeft(death.recap)
            byHunter[death.guid] = byHunter[death.guid] or {}
            table.insert(byHunter[death.guid], death)
        end
    end
    for guid, list in pairs(byHunter) do
        local count = CountFeigns(guid, from, to)
        table.sort(list, function(a, b) return (a.left or 0.01) > (b.left or 0.01) end)
        for index, death in ipairs(list) do
            local left = death.left or 0.01
            death.isFeigned = left >= 0.5 or index <= count and left > 0
        end
    end
    for index = #deaths, 1, -1 do
        if deaths[index].isFeigned then table.remove(deaths, index) end
    end
end

-- Copies a session. Returns nil while the game still hides the numbers, or { p, w, g, y } as in a saved
-- fight and the length of the session. fight.roster has the group; with fight.isOwn it is only the player.
-- The fight lasted from fight.from to fight.to, if known.
local function ReadSession(fight, sessionID)
    local players, byGUID, hurt, deaths, length = {}, {}, {}, {}, nil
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
                if not member and not fight.isOwn and class and class ~= "" and not issecretvalue(source.name) then
                    member = { n = ns.CleanText(source.name, 80), c = class }
                end
                if member then
                    local player = byGUID[guid]
                    if not player then
                        player = { n = member.n, c = member.c, source = source }
                        byGUID[guid] = player
                        table.insert(players, player)
                    end
                    if metric.key == "x" then -- one line per death
                        local at = source.deathTimeSeconds
                        table.insert(deaths, {
                            guid = guid, n = member.n, c = member.c, recap = source.deathRecapID,
                            t = not issecretvalue(at) and at and at >= 0 and math.floor(at) or nil,
                        })
                    else
                        player[metric.key] = (player[metric.key] or 0) + math.floor(amount + 0.5)
                    end
                end
            end
        end
    end
    DropFeigned(deaths, fight.from, fight.to)
    for _, death in ipairs(deaths) do
        local player = byGUID[death.guid]
        player.x = (player.x or 0) + 1
        death.guid, death.left, death.isFeigned = nil, nil, nil
    end
    for _, player in ipairs(players) do
        for _, metric in ipairs(Fights.METRICS) do
            if metric.isRate and player[metric.key] then
                local spells = ReadSpells(sessionID, metric.meter, player.source)
                player[metric.key .. "s"] = PackSpells(spells)
                if metric.key == "t" then hurt = AddEntries(hurt, spells, "i") end
            end
        end
        player.source = nil
    end
    table.sort(players, function(a, b) return a.n < b.n end)
    table.sort(deaths, function(a, b)
        if a.t ~= b.t then return (a.t or math.huge) < (b.t or math.huge) end
        return a.n < b.n
    end)
    for _, death in ipairs(Cut(deaths, Fights.MAX_DEATHS)) do
        death.h, death.recap = ReadHits(death.recap), nil
    end
    return { p = players, w = Cut(hurt, MAX_LISTED), g = ReadEnemies(sessionID), y = deaths }, length
end

-- Makes room among fights of a kind by dropping the oldest wipe or trash, or the oldest
-- kill if there are none.
local function Trim(saved, kind)
    local count, oldest, oldestKill = 0, nil, nil
    for index, fight in ipairs(saved) do
        if Kind(fight, Size(fight)) == kind then
            count = count + 1
            if fight.k then oldestKill = oldestKill or index else oldest = oldest or index end
        end
    end
    if count > MAX_FIGHTS then table.remove(saved, oldest or oldestKill) end
end

-- Fields a fight has because of where it was.
local function NewFight(here, run)
    local difficulty = here.difficultyName
    return {
        z = here.name, d = here.type == "party" or nil, o = here == WORLD or nil,
        v = here.difficulty, run = run.id, at = ns.Now(), s = math.max(1, GetNumGroupMembers()),
        vn = difficulty ~= "" and difficulty or nil,
    }
end

local function Save(fight, read, length)
    local saved, result = Saved(), fight.result
    result.l = math.max(1, math.floor((length or fight.length or 0) + 0.5))
    result.p, result.w, result.g, result.y = read.p, read.w, read.g, read.y
    table.insert(saved, result)
    Trim(saved, Kind(result, Size(result)))
    ns.Fire("changed")
end

local function SaveTrash(entry, read, length)
    local saved, sum = Saved(), nil
    for _, fight in ipairs(saved) do
        if fight.tr and fight.run == entry.run.id then sum = fight end
    end
    if not sum then
        sum = NewFight(entry.here, entry.run)
        sum.n, sum.tr, sum.l, sum.p = "Trash", true, 0, {}
        table.insert(saved, sum)
    end
    sum.s = math.max(sum.s or 1, GetNumGroupMembers())
    sum.at, sum.l = ns.Now(), sum.l + math.floor((length or 0) + 0.5)
    AddPlayers(sum, read.p)
    sum.w = Cut(AddEntries(sum.w, read.w, "i"), MAX_LISTED)
    sum.g = Cut(AddEntries(sum.g, read.g, "n"), MAX_LISTED)
    sum.y = sum.y or {}
    for _, death in ipairs(read.y) do
        death.t = nil -- counted from the start of one of many fights
        table.insert(sum.y, death)
    end
    Cut(sum.y, Fights.MAX_DEATHS)
    Trim(saved, Kind(sum, Size(sum)))
    ns.Fire("changed")
end

-- A fight in the open world, named after the enemies that took the most damage.
local function SaveWorld(entry, read, length)
    local result, enemies = NewFight(entry.here, entry.run), read.g or {}
    result.n = enemies[1] and enemies[1].n or "Combat"
    if enemies[2] then result.n = ("%s and %d more"):format(result.n, #enemies - 1) end
    Save({ result = result }, read, length)
end

local function ReadTrash()
    local roster = Roster()
    local own = { [UnitGUID("player")] = roster[UnitGUID("player")] }
    for id, entry in pairs(trash) do
        if GetTime() - entry.updatedAt >= QUIET_TIME then
            entry.triedAt = entry.triedAt or GetTime()
            local isWorld = entry.here == WORLD
            local read, length = ReadSession({ roster = isWorld and own or roster, isOwn = isWorld,
                from = entry.startedAt, to = entry.updatedAt }, id)
            if read or GetTime() - entry.triedAt > GIVE_UP then
                trash[id], copied[id] = nil, true
                if read and read.p[1] then (isWorld and SaveWorld or SaveTrash)(entry, read, length) end
            end
        end
    end
end

local function ReadPending()
    if not pending[1] and not next(trash) then return end
    if not InCombatLockdown() then
        local waiting = {}
        for _, fight in ipairs(pending) do
            fight.triedAt = fight.triedAt or GetTime()
            local sessionID, read, length = FindSession(fight), nil, nil
            if sessionID then read, length = ReadSession(fight, sessionID) end
            if sessionID and read then trash[sessionID], copied[sessionID] = nil, true end
            if read then
                Save(fight, read, length)
            elseif GetTime() - fight.triedAt > (sessionID and GIVE_UP or GIVE_UP_MISSING) then
                Save(fight, { p = {} }, nil)
            else
                table.insert(waiting, fight)
            end
        end
        pending = waiting
        if not pending[1] then ReadTrash() end -- one of its sessions may turn out to be a boss
    end
    if pending[1] or next(trash) then ns.Soon(RETRY_DELAY, ReadPending) end
end

local handlers = {}

function handlers.ENCOUNTER_START(encounterID)
    current = nil
    if AnySecret(encounterID) or not ns.db.recordFights or not ns.InstanceHere() then return end
    current = { e = encounterID, startedAt = GetTime() }
end

function handlers.DAMAGE_METER_COMBAT_SESSION_UPDATED(_, sessionID)
    if issecretvalue(sessionID) or sessionID == 0 then return end -- 0 is the overall session
    if current then
        current.session = sessionID
        if trash[sessionID] then -- the pull began before the boss did
            current.pulledAt, trash[sessionID] = trash[sessionID].startedAt, nil
        end
        return
    elseif trash[sessionID] then
        trash[sessionID].updatedAt = GetTime()
        return
    elseif copied[sessionID] or not ns.db.recordFights then
        return
    end
    for _, fight in ipairs(pending) do
        if fight.session == sessionID then return end
    end
    local here = ns.InstanceHere()
    -- Battlegrounds are neither.
    if here == nil and ns.db.recordWorldFights and select(2, GetInstanceInfo()) == "none" then here = WORLD end
    if not here then return end
    trash[sessionID] = { here = here, run = RunFor(here), startedAt = GetTime(), updatedAt = GetTime() }
    ns.Soon(RETRY_DELAY, ReadPending)
end

-- The meter was emptied, and starts numbering again.
function handlers.DAMAGE_METER_RESET()
    trash, copied = {}, {}
end

function handlers.ENCOUNTER_END(encounterID, name, _, _, success)
    local started = current
    current = nil
    if AnySecret(encounterID, name, success) or not ns.db.recordFights then return end
    local here = ns.InstanceHere()
    if not here then return end
    if started and started.e ~= encounterID then started = nil end
    local run = RunFor(here, encounterID)
    local result = NewFight(here, run)
    result.e, result.n, result.k = encounterID, name, success == 1 or nil
    if result.k then run.killed[encounterID] = true end
    table.insert(pending, {
        n = name, result = result,
        length = started and GetTime() - started.startedAt, session = started and started.session,
        from = started and (started.pulledAt or started.startedAt), to = GetTime(),
        roster = Roster(),
    })
    ns.Soon(READ_DELAY, ReadPending)
end

handlers.UNIT_FLAGS = WatchFeign

-- Whoever leaves during a boss fight may never hear that it ended.
function handlers.PLAYER_ENTERING_WORLD() current = nil end

function handlers.PLAYER_REGEN_ENABLED()
    if pending[1] or next(trash) then ns.Soon(READ_DELAY, ReadPending) end
end

local events = CreateFrame("Frame")
for event in pairs(handlers) do events:RegisterEvent(event) end
events:SetScript("OnEvent", function(_, event, ...)
    if ns.me then handlers[event](...) end
end)
