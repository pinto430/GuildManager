-- Records of finished raids: who was there, which bosses died, and notable loot.
--
-- Recording is automatic. In a raid group that is at least half guild members, the addon
-- notes every boss kill, who was in the group, and the winners of group loot. The game
-- blocks addon messages inside raids, so the record is shared after leaving.
--
-- Only ranks with the "Record raids" permission share records. The group leader's addon goes first,
-- and the others stay quiet unless they saw more.
local _, ns = ...

local History = {}
ns.History = History

local Store, Permissions = ns.Store, ns.Permissions

local SHARED_FOR = 90 * ns.DAY -- after this, members keep what they already have
local RUN_GAP = 6 * 60 * 60 -- a kill later than this after the last one starts a new record
local SAME_RUN_MARGIN = 60 * 60
local NOTABLE_QUALITY = 4 -- epic
local MAX_MEMBERS, MAX_BOSSES, MAX_LOOT = 80, 30, 60

local function CleanList(list, limit, clean)
    local result = {}
    if type(list) ~= "table" then return result end
    for index = 1, limit do
        local entry = type(list[index]) == "table" and clean(list[index])
        if entry then table.insert(result, entry) end
    end
    return result
end

-- Contents: t raid name, mp the game's map number, s first kill, f last kill,
--   b bosses  { n name, t time of the kill }
--   m members { n name, c class, k number of kills they were there for }
--   l loot    { i item ID, n name, q quantity, w winner, b boss name }
--   u link to the combat log on Warcraft Logs, or nil. 0.4.0 drops it when passing a record on.
-- A record without bosses only adds a link to the same raid recorded by someone else.
-- The part of a Warcraft Logs link that matters, or nil if it isn't one. Other sites are
-- refused, because members will open what others post.
function History.CleanLink(text)
    if type(text) ~= "string" then return nil end
    local host, report = strtrim(text):match("^https?://([%w%.%-]+)/reports/([%w:]+)")
    if not host or #host > 40 or #report > 40 then return nil end
    host = host:lower()
    if host ~= "warcraftlogs.com" and host:sub(-17) ~= ".warcraftlogs.com" then return nil end
    return "https://" .. host .. "/reports/" .. report
end

Store.DefineKind("H", false, function(data)
    local title = ns.CleanText(data.t, 60)
    local start, finish = ns.CleanInteger(data.s, 1, 2 ^ 40), ns.CleanInteger(data.f, 1, 2 ^ 40)
    if title == "" or not start or not finish or finish < start then return nil end
    local seen = {}
    return {
        t = title, s = start, f = finish, mp = ns.CleanInteger(data.mp, 0, 2 ^ 31 - 1) or 0,
        u = History.CleanLink(data.u),
        b = CleanList(data.b, MAX_BOSSES, function(boss)
            local name = ns.CleanText(boss.n, 60)
            return name ~= "" and { n = name, t = ns.CleanInteger(boss.t, 0, 2 ^ 40) or start } or nil
        end),
        m = CleanList(data.m, MAX_MEMBERS, function(member)
            local name = ns.CleanText(member.n, 80)
            if name == "" or seen[name] then return nil end
            seen[name] = true
            return {
                n = name, k = ns.CleanInteger(member.k, 1, MAX_BOSSES) or 1,
                c = type(member.c) == "string" and member.c:match("^%u+$") and member.c:sub(1, 20) or nil,
            }
        end),
        l = CleanList(data.l, MAX_LOOT, function(entry)
            local item = ns.CleanItem(entry)
            if not item then return nil end
            local winner, boss = ns.CleanText(entry.w, 80), ns.CleanText(entry.b, 60)
            item.w = winner ~= "" and winner or nil
            item.b = boss ~= "" and boss or nil
            return item
        end),
    }
end)

-- Reading ------------------------------------------------------------------------------

-- Our own lasting copy of every record we accepted. It outlives the shared one, and stays
-- when its author later loses their rank or leaves the guild.
local function Archive()
    local guild = ns.guildKey and ns.db.guilds[ns.guildKey]
    if not guild then return {} end
    guild.history = guild.history or {}
    return guild.history
end

ns.On("changed", function()
    if not Store.IsOpen() then return end
    local archive = Archive()
    for id in pairs(archive) do
        local record = Store.Get(id)
        if record and record.x then archive[id] = nil end
    end
    if not Permissions.IsReady() then return end -- can't check authors yet
    for _, record in ipairs(Store.List("H")) do
        local old = archive[record.id]
        if old and old.r < record.r or not old and Permissions.Can(record.a, "history") then
            archive[record.id] = record
        end
    end
end)

-- The same raid, recorded by two people? Two groups can raid the same place at once, so
-- the members have to match too.
local function IsSameRun(a, b)
    if a.mp ~= b.mp or a.s > b.f + SAME_RUN_MARGIN or b.s > a.f + SAME_RUN_MARGIN then return false end
    local names, shared = {}, 0
    for _, member in ipairs(a.m) do names[member.n] = true end
    for _, member in ipairs(b.m) do
        if names[member.n] then shared = shared + 1 end
    end
    return shared * 2 > math.min(#a.m, #b.m)
end

local function IsBetter(a, b)
    if #a.d.b ~= #b.d.b then return #a.d.b > #b.d.b end
    if #a.d.l ~= #b.d.l then return #a.d.l > #b.d.l end
    if #a.d.m ~= #b.d.m then return #a.d.m > #b.d.m end
    return a.id < b.id
end

-- Every record from someone allowed to make them, in no particular order.
local function AllRecords()
    local byId, all = {}, {}
    for id, record in pairs(Archive()) do byId[id] = record end
    for _, record in ipairs(Store.List("H")) do
        if not byId[record.id] and Permissions.Can(record.a, "history") then byId[record.id] = record end
    end
    for _, record in pairs(byId) do table.insert(all, record) end
    return all
end

-- Past raids, newest first. If several people recorded one, only the fullest is listed.
function History.List()
    local all, list = AllRecords(), {}
    table.sort(all, IsBetter)
    for _, record in ipairs(all) do
        local isCopy = #record.d.b == 0
        for _, kept in ipairs(list) do
            if IsSameRun(kept.d, record.d) then
                isCopy = true
                break
            end
        end
        if not isCopy then table.insert(list, record) end
    end
    table.sort(list, function(a, b)
        if a.d.s ~= b.d.s then return a.d.s > b.d.s end
        return a.id < b.id
    end)
    return list
end

-- The newest link to the combat log of a raid and who added it, or nil.
function History.Link(record)
    local newest
    for _, other in ipairs(AllRecords()) do
        if other.d.u and (not newest or other.r > newest.r) and IsSameRun(other.d, record.d) then newest = other end
    end
    if newest then return newest.d.u, newest.a end
end

function History.Summary(record)
    local bosses, drops = #record.d.b, #record.d.l
    return ("%d boss%s, %d player%s, %d drop%s"):format(bosses, bosses == 1 and "" or "es",
        #record.d.m, #record.d.m == 1 and "" or "s", drops, drops == 1 and "" or "s")
end

-- Editing ------------------------------------------------------------------------------

function History.IsMine(record)
    return record.a == ns.me
end

-- Once the shared copy has expired, a record can no longer be changed for everyone.
function History.CanEdit(record)
    local shared = Store.Get(record.id)
    return History.IsMine(record) and shared ~= nil and not shared.x and shared.e > ns.Now()
end

-- Anyone whose rank can record raids can add a link, also to a raid someone else recorded.
function History.CanLink(record)
    return Permissions.Can(ns.me, "history") and record.d.f + SHARED_FOR > ns.Now()
end

-- Sets our own link for a raid, or removes it if link is nil. Returns true if it worked.
function History.SetLink(record, link)
    if not History.CanLink(record) then return false end
    local target
    for _, own in ipairs(Store.List("H")) do
        if own.a == ns.me and IsSameRun(own.d, record.d) then
            if not target or own.id == record.id then target = own end
            if not link and #own.d.b == 0 then
                Store.Delete(own.id)
            elseif not link and own.d.u then
                local data = {}
                for key, value in pairs(own.d) do data[key] = value end
                data.u = nil
                Store.Put("H", own.id, nil, data, own.e)
            end
        end
    end
    if not link then return true end
    local source, data = target or record, {}
    for key, value in pairs(source.d) do data[key] = value end
    data.u = link
    if not target then data.b, data.l = {}, {} end
    return Store.Put("H", target and target.id or Store.NewId(), nil, data,
        target and target.e or record.d.f + SHARED_FOR) ~= nil
end

-- Quotes a value for a spreadsheet. Names come from other players, so nothing may start a formula.
local function Cell(value)
    local text = tostring(value or "")
    if text:find("^[=+%-@]") then text = "'" .. text end
    return text:find('[,"]') and '"' .. text:gsub('"', '""') .. '"' or text
end

-- A raid as comma-separated text for a spreadsheet.
function History.Export(record)
    local data, lines = record.d, {}
    local function Add(...)
        local cells = {}
        for index = 1, select("#", ...) do cells[index] = Cell((select(index, ...))) end
        table.insert(lines, table.concat(cells, ","))
    end
    local function Time(timestamp) return date("%Y-%m-%d %H:%M", timestamp) end
    Add("Raid", "First kill", "Last kill", "Recorded by", "Combat log")
    Add(data.t, Time(data.s), Time(data.f), record.a, (History.Link(record)))
    Add()
    Add("Boss", "Killed")
    for _, boss in ipairs(data.b) do Add(boss.n, Time(boss.t)) end
    Add()
    Add("Player", "Main", "Class", "Bosses", "Bosses in total")
    for _, member in ipairs(data.m) do Add(member.n, ns.Members.MainOf(member.n), member.c, member.k, #data.b) end
    Add()
    Add("Item", "Item ID", "Quantity", "Winner", "Boss")
    for _, item in ipairs(data.l) do Add(item.n, item.i, item.q, item.w, item.b) end
    return table.concat(lines, "\n")
end

local function SaveLoot(id, change)
    local record = Store.Get(id)
    if not record or not History.CanEdit(record) then return nil end
    local data = {}
    for key, value in pairs(record.d) do data[key] = value end
    data.l = {}
    for _, item in ipairs(record.d.l) do table.insert(data.l, item) end
    change(data.l)
    return Store.Put("H", id, nil, data, record.e)
end

function History.AddLoot(id, item, winner)
    local record = Store.Get(id)
    if not record or #(record.d.l or {}) >= MAX_LOOT then return nil end
    return SaveLoot(id, function(loot)
        table.insert(loot, { i = item.i, n = item.n, q = item.q or 1, w = winner })
    end)
end

function History.RemoveLoot(id, index)
    return SaveLoot(id, function(loot) table.remove(loot, index) end)
end

function History.Remove(record)
    if not History.IsMine(record) then return end
    Archive()[record.id] = nil
    Store.Delete(record.id)
    ns.Fire("changed")
end

-- Recording ----------------------------------------------------------------------------

-- The raid being recorded is saved per character, so a reload or disconnect loses nothing:
--   map, title, guild, start, last, bosses
--   members  { n, c, k, guid }
--   loot     { i, n, q, w, b, encounter, source, key, sent }
--   isGuild  true once half the group was from the guild
--   led      true if we led the group at the last kill
--   dirty    true if something hasn't been shared yet
--   id       our shared record, once there is one
local function CurrentRun()
    return ns.db.runs[UnitGUID("player")]
end

local function AnySecret(...)
    for index = 1, select("#", ...) do
        if issecretvalue((select(index, ...))) then return true end
    end
    return false
end

local function RaidMap()
    local title, instanceType, _, _, _, _, _, map = GetInstanceInfo()
    if AnySecret(title, instanceType, map) or instanceType ~= "raid" then return nil end
    return map, title
end

local function SortedMembers(run)
    local list = {}
    for _, member in ipairs(run.members) do table.insert(list, { n = member.n, c = member.c, k = member.k }) end
    table.sort(list, function(a, b) return a.n < b.n end)
    return list
end

local function IsNotable(item)
    local quality = item.i and C_Item.GetItemQualityByID(item.i)
    return not quality or quality >= NOTABLE_QUALITY
end

-- Adds what we recorded since last time to the loot already shared, so corrections made
-- by hand aren't undone.
local function MergeLoot(run, shared)
    local list = {}
    for _, item in ipairs(shared) do
        table.insert(list, { i = item.i, n = item.n, q = item.q, w = item.w, b = item.b })
    end
    for _, item in ipairs(run.loot) do
        if not item.sent then
            if IsNotable(item) and #list < MAX_LOOT then
                table.insert(list, { i = item.i, n = item.n, q = item.q, w = item.w, b = item.b })
            end
        elseif item.w and item.sent == "open" then
            -- The roll ended after we shared the item.
            for _, other in ipairs(list) do
                if other.i == item.i and other.b == item.b and not other.w then
                    other.w = item.w
                    break
                end
            end
        end
        item.sent = item.w and "won" or "open"
    end
    return list
end

local function Share(run)
    run.dirty = false
    if not run.isGuild or not run.bosses[1] or run.guild ~= ns.guildKey then return end
    if not Permissions.Can(ns.me, "history") then return end

    local old = run.id and Store.Get(run.id)
    local data = {
        t = run.title, mp = run.map, s = run.start, f = run.last,
        b = run.bosses, m = SortedMembers(run), l = {},
    }
    if not old then
        local drops = 0
        for _, item in ipairs(run.loot) do
            if IsNotable(item) then drops = drops + 1 end
        end
        for _, record in ipairs(Store.List("H")) do
            if record.a ~= ns.me and Permissions.Can(record.a, "history") and IsSameRun(record.d, data)
                and #record.d.b >= #data.b and #record.d.l >= drops then
                return -- someone else's record already has all of this
            end
        end
    end
    data.l = MergeLoot(run, old and not old.x and old.d.l or {})
    data.u = old and old.d.u
    run.id = run.id or Store.NewId()
    local record = Store.Put("H", run.id, nil, data, run.last + SHARED_FOR)
    if record and ns.db.alerts then
        ns.Print(("Saved the record of %s: %s. See Raids > History."):format(record.d.t, History.Summary(record)))
    end
end

local sharePending = false

local function ShareWhenOutside()
    local run = CurrentRun()
    if sharePending or not run or not run.dirty or not ns.guildKey or RaidMap() then return end
    sharePending = true
    -- The leader goes first. The others wait to see whether that covered everything.
    local delay = run.led and 10 or 60 + math.random() * 60
    C_Timer.After(delay, function()
        sharePending = false
        local current = CurrentRun()
        if current and current.dirty and ns.guildKey and not RaidMap() then Share(current) end
    end)
end

-- The run for the raid we are in, started if needed.
local function RunHere()
    local map, title = RaidMap()
    local run, now = CurrentRun(), ns.Now()
    if not map or not ns.guildKey then return nil end
    if run and run.map == map and run.guild == ns.guildKey and now - run.last < RUN_GAP then return run end
    if run and run.dirty then Share(run) end
    run = {
        map = map, title = title, guild = ns.guildKey, start = now, last = now,
        bosses = {}, members = {}, loot = {},
    }
    ns.db.runs[UnitGUID("player")] = run
    return run
end

-- Counts everyone in the group as present for a kill.
local function CountMembers(run)
    local byName, total, fromGuild = {}, GetNumGroupMembers(), 0
    for _, member in ipairs(run.members) do byName[member.n] = member end
    local myName = ns.UnitFullName("player")
    for index = 1, total do
        local unit = "raid" .. index
        local name, guid, _, class = ns.UnitFullName(unit), UnitGUID(unit), UnitClass(unit)
        if name and not AnySecret(guid, class) then
            if name == myName then name = ns.me end
            local member = byName[name]
            if not member then
                member = { n = name, k = 0 }
                byName[name] = member
                table.insert(run.members, member)
            end
            member.k, member.c, member.guid = member.k + 1, class, guid
            if UnitIsInMyGuild(unit) then fromGuild = fromGuild + 1 end
        end
    end
    if total > 0 and fromGuild * 2 >= total then run.isGuild = true end
end

local function OnEncounterEnd(encounterID, name, _, _, success)
    if AnySecret(encounterID, name, success) or success ~= 1 or not IsInRaid() then return end
    local run = RunHere()
    if not run then return end
    local now = ns.Now()
    if not run.bosses[1] then run.start = now end
    run.last = now
    table.insert(run.bosses, { n = name, t = now })
    run.led = UnitIsGroupLeader("player") and true or false
    run.dirty = true
    CountMembers(run)
end

-- Loot sources may give only a first name. Use the full one if it can only be one person.
local function FindMember(run, name, guid)
    local match
    local full = name:gsub("%-", " ")
    for _, member in ipairs(run.members) do
        if guid and member.guid == guid or member.n == full then return member.n end
    end
    for _, member in ipairs(run.members) do
        if member.n:match("^%S+") == name then
            if match then return name end
            match = member.n
        end
    end
    return match or name
end

local function BossName(encounterID)
    local info = C_LootHistory.GetInfoForEncounter(encounterID)
    local name = info and info.encounterName
    return name and not issecretvalue(name) and name or nil
end

-- One drop can be reported by both sources below. key is unique within a source.
local function AddLoot(run, source, key, encounterID, link, quantity, winner)
    local itemID = C_Item.GetItemInfoInstant(link)
    if not itemID then return end
    for _, item in ipairs(run.loot) do
        if item.source == source and item.key == key then
            if winner and item.w ~= winner then
                item.w = winner
                run.dirty = true
            end
            return
        end
    end
    for _, item in ipairs(run.loot) do
        if item.source ~= source and item.i == itemID and item.encounter == encounterID and not item.matched then
            item.matched = true
            if winner and not item.w then
                item.w = winner
                run.dirty = true
            end
            return
        end
    end
    table.insert(run.loot, {
        i = itemID, n = link:match("%[(.-)%]") or C_Item.GetItemNameByID(itemID) or ("Item " .. itemID),
        q = quantity, w = winner, b = BossName(encounterID),
        encounter = encounterID, source = source, key = key,
    })
    run.dirty = true
end

-- Rolls can end after we left, so this also accepts loot for a recent run.
local function RunForLoot()
    local run = CurrentRun()
    return RunHere() or (run and ns.Now() - run.last < RUN_GAP and run) or nil
end

-- Group loot: the game's own roll history.
local function OnRollUpdate(encounterID, lootListKey)
    if AnySecret(encounterID, lootListKey) then return end
    local run = RunForLoot()
    local drop = run and C_LootHistory.GetSortedInfoForDrop(encounterID, lootListKey)
    if not drop or AnySecret(drop.itemHyperlink, drop.winner) then return end
    local winner = drop.winner
    local name
    if winner and not AnySecret(winner.isSelf, winner.playerName, winner.playerGUID) then
        name = winner.isSelf and ns.me or FindMember(run, winner.playerName, winner.playerGUID)
    end
    AddLoot(run, "roll", encounterID .. ":" .. lootListKey, encounterID, drop.itemHyperlink, 1, name)
end

-- Loot handed out without a roll.
local function OnLootReceived(encounterID, _, link, quantity, name)
    if AnySecret(encounterID, link, quantity, name) or not link or not name then return end
    local run = RunForLoot()
    if not run then return end
    run.received = (run.received or 0) + 1
    AddLoot(run, "given", run.received, encounterID, link, quantity, FindMember(run, name))
end

local handlers = {
    ENCOUNTER_END = OnEncounterEnd,
    LOOT_HISTORY_UPDATE_DROP = OnRollUpdate,
    ENCOUNTER_LOOT_RECEIVED = OnLootReceived,
    PLAYER_ENTERING_WORLD = function() end, -- only for the check below
}

local events = CreateFrame("Frame")
for event in pairs(handlers) do events:RegisterEvent(event) end
events:SetScript("OnEvent", function(_, event, ...)
    if not ns.me then return end
    handlers[event](...)
    ShareWhenOutside()
end)
-- Also covers logging in with something unshared, once the guild is known.
ns.On("changed", ShareWhenOutside)
