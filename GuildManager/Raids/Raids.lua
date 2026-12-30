-- Raids and their sign-ups.
local _, ns = ...

local Raids = {}
ns.Raids = Raids

local Store, Profiles, Permissions = ns.Store, ns.Profiles, ns.Permissions

Raids.ROLES = {
    { key = "T", name = "Tank", plural = "tanks", atlas = "UI-LFG-RoleIcon-Tank-Micro" },
    { key = "H", name = "Healer", plural = "healers", atlas = "UI-LFG-RoleIcon-Healer-Micro" },
    { key = "D", name = "Damage", plural = "damage", atlas = "UI-LFG-RoleIcon-DPS-Micro" },
}
Raids.STATUS_NAMES = { y = "Signed up", s = "Standby only", m = "Maybe", n = "Can't come" }
Raids.MAX_ITEMS = 15
Raids.MAX_DAYS_AHEAD = 60

local KEEP_AFTER_START = ns.DAY / 2
local MAX_PICKS = 100

local roleByKey = {}
for _, role in ipairs(Raids.ROLES) do roleByKey[role.key] = role end

function Raids.Role(key)
    return roleByKey[key]
end

-- The same item can be required once per audience.
function Raids.ItemKey(item)
    return (item.i or item.n:lower()) .. "/" .. (item.f or "ALL")
end

-- A checked list of items with an audience (f), without duplicates.
function Raids.CleanItems(list)
    local clean, seen = {}, {}
    if type(list) ~= "table" then return clean end
    for index = 1, Raids.MAX_ITEMS do
        local item = ns.CleanItem(list[index])
        if item then
            local audience = list[index].f
            item.f = audience ~= "ALL" and Profiles.Audience(audience) and audience or nil
            local key = Raids.ItemKey(item)
            if not seen[key] then table.insert(clean, item) end
            seen[key] = true
        end
    end
    return clean
end

-- Raid contents: t title, pf profile (see Profiles.lua), s start time, T/H/D wanted per role,
-- n notes, c required items (f = who for, see Profiles.AUDIENCES, or nil for everyone),
-- pk the leader's picks: [player] = "c" (confirmed) or "b" (standby).
Store.DefineKind("R", false, function(data)
    local title = ns.CleanText(data.t, 60)
    local start = ns.CleanInteger(data.s, 1, 2 ^ 40)
    if title == "" or not start then return nil end
    local clean = { t = title, s = start, n = ns.CleanText(data.n, 250), c = Raids.CleanItems(data.c), pk = {} }
    clean.pf = type(data.pf) == "string" and #data.pf <= 20 and data.pf:match("^%l+$") or nil
    for _, role in ipairs(Raids.ROLES) do
        clean[role.key] = ns.CleanInteger(data[role.key], 0, 40) or 0
    end
    if type(data.pk) == "table" then
        local count = 0
        for name, pick in pairs(data.pk) do
            if type(name) == "string" and #name <= 80 and (pick == "c" or pick == "b") and count < MAX_PICKS then
                clean.pk[name] = pick
                count = count + 1
            end
        end
    end
    return clean
end)

-- Sign-up contents: ro role, st status (y yes, s standby only, m maybe, n no), c class, n note,
-- t when they joined the line for this role, which decides who gets a spot,
-- at the start time they agreed to, so a rescheduled raid can ask again,
-- b the required items they bring, like the raid's c, or nil if none.
Store.DefineKind("S", true, function(data)
    if not roleByKey[data.ro] or not Raids.STATUS_NAMES[data.st] then return nil end
    local brings = Raids.CleanItems(data.b)
    return {
        b = brings[1] and brings or nil, ro = data.ro, st = data.st,
        c = type(data.c) == "string" and data.c:match("^%u+$") and data.c:sub(1, 20) or nil,
        n = ns.CleanText(data.n, 80),
        at = ns.CleanInteger(data.at, 0, 2 ^ 40) or 0,
        t = ns.CleanInteger(data.t, 0, 2 ^ 40),
    }
end)

-- Raids by people whose rank can create them, soonest first.
function Raids.List()
    local list = {}
    for _, raid in ipairs(Store.List("R")) do
        if Permissions.Can(raid.a, "raid") then table.insert(list, raid) end
    end
    table.sort(list, function(a, b)
        if a.d.s ~= b.d.s then return a.d.s < b.d.s end
        return a.id < b.id
    end)
    return list
end

-- Creates a raid, or updates our own when an ID is given.
function Raids.Save(id, data)
    if not Permissions.Can(ns.me, "raid") then return nil end
    local old = id and Store.Get(id)
    data.pk = old and old.d.pk or {}
    return Store.Put("R", id or Store.NewId(), nil, data, (tonumber(data.s) or 0) + KEEP_AFTER_START)
end

function Raids.Cancel(id)
    Store.Delete(id)
end

function Raids.IsMine(raid)
    return raid.a == ns.me
end

function Raids.MySignup(raid)
    local signup = Store.Get(raid.id .. ":" .. ns.me)
    return signup and not signup.x and signup or nil
end

-- brings: items they commit to, or nil to keep what they chose before. Those who can't come
-- bring nothing.
function Raids.SignUp(raid, role, status, note, brings)
    -- Changing a note keeps your place in line; changing role or status doesn't.
    local old, joined = Raids.MySignup(raid), ns.Now()
    if old and old.d.ro == role and old.d.st == status then
        joined = old.d.t or old.r
    end
    -- Kept well past the start, in case the raid is moved later.
    local expiry = math.max(raid.d.s, ns.Now()) + 30 * ns.DAY
    return Store.Put("S", raid.id .. ":" .. ns.me, raid.id, {
        ro = role, st = status, c = ns.myClass, n = note, at = raid.d.s, t = joined,
        b = status ~= "n" and (brings or old and old.d.b) or nil,
    }, expiry)
end

-- How many of a required item are in a list of commitments.
function Raids.Amount(brings, item)
    for _, entry in ipairs(brings or {}) do
        if Raids.ItemKey(entry) == Raids.ItemKey(item) then return entry.q end
    end
    return 0
end

-- A copy of a list of commitments with another amount of one item. 0 takes it out.
function Raids.WithAmount(brings, item, quantity)
    local list = {}
    for _, entry in ipairs(brings or {}) do
        if Raids.ItemKey(entry) ~= Raids.ItemKey(item) then table.insert(list, entry) end
    end
    if quantity > 0 then table.insert(list, { i = item.i, n = item.n, f = item.f, q = quantity }) end
    return list
end

-- Our sign-up if it can hold commitments.
function Raids.CanCommit(raid)
    local signup = Raids.MySignup(raid)
    return signup and signup.d.st ~= "n" and signup or nil
end

-- Changes what we bring without changing our answer or our place in line.
function Raids.Commit(raid, item, quantity)
    local signup = Raids.CanCommit(raid)
    if not signup then return nil end
    local data = {}
    for key, value in pairs(signup.d) do data[key] = value end
    data.t = signup.d.t or signup.r
    data.b = Raids.WithAmount(signup.d.b, item, quantity)
    return Store.Put("S", signup.id, raid.id, data, signup.e)
end

-- Who brings a required item, from a roster:
--   isShared, needed, done   items for a shared one, otherwise players with a spot
--   people  { entry, quantity } of everyone bringing it. Only those with a spot count for done.
--   missing names of players with a spot who should bring their own but haven't said so
function Raids.Commitments(roster, item)
    local isShared = item.f == Profiles.SHARED
    local result = { isShared = isShared, needed = isShared and item.q or 0, done = 0, people = {}, missing = {} }
    for _, entry in ipairs(roster) do
        local signup, isGoing = entry.signup.d, entry.place == "going"
        if entry.place ~= "no" and Profiles.AppliesTo(item, { role = signup.ro, class = signup.c }) then
            local quantity = Raids.Amount(signup.b, item)
            if quantity > 0 then table.insert(result.people, { entry = entry, quantity = quantity }) end
            if isGoing and isShared then
                result.done = result.done + quantity
            elseif isGoing then
                result.needed = result.needed + 1
                if quantity > 0 then
                    result.done = result.done + 1
                else
                    table.insert(result.missing, entry.name)
                end
            end
        end
    end
    return result
end

-- How many of the items we should bring ourselves we haven't committed to yet.
function Raids.Uncommitted(raid)
    local signup, count = Raids.CanCommit(raid), 0
    if not signup then return 0 end
    for _, item in ipairs(raid.d.c) do
        if item.f ~= Profiles.SHARED and Raids.Amount(signup.d.b, item) == 0
            and Profiles.AppliesTo(item, { role = signup.d.ro, class = signup.d.c }) then
            count = count + 1
        end
    end
    return count
end

function Raids.Withdraw(raid)
    Store.Delete(raid.id .. ":" .. ns.me)
end

-- pick is "c" (confirmed), "b" (standby) or nil to decide by sign-up order.
function Raids.SetPick(raid, name, pick)
    if not Raids.IsMine(raid) then return end
    local data = {}
    for key, value in pairs(raid.d) do data[key] = value end
    data.pk = {}
    for other, value in pairs(raid.d.pk) do data.pk[other] = value end
    data.pk[name] = pick
    Store.Put("R", raid.id, nil, data, raid.e)
end

local PLACE_ORDER = { going = 1, standby = 2, maybe = 3, no = 4 }
local ROLE_ORDER = { T = 1, H = 2, D = 3 }

-- Earlier sign-ups come first. A join time can't be later than the record itself.
local function ByJoinTime(a, b)
    if a.joined ~= b.joined then return a.joined < b.joined end
    return a.name < b.name
end

-- Gives out the spots of each role. Confirmed players always get one, then sign-ups in
-- order. The rest are on standby: people who found the role full, then those who only
-- offered to stand by, then those the leader moved there. When someone drops out, the
-- next one moves up by itself, because every addon works this out from the same records.
local function AssignPlaces(raid, roster)
    -- A raid without any numbers has no limits.
    local isOpen = raid.d.T + raid.d.H + raid.d.D == 0
    for _, role in ipairs(Raids.ROLES) do
        local lines, free = { {}, {}, {} }, raid.d[role.key]
        for _, entry in ipairs(roster) do
            local status = entry.signup.d.st
            if entry.signup.d.ro == role.key then
                if status == "m" or status == "n" then
                    entry.place = status == "m" and "maybe" or "no"
                elseif entry.pick == "c" then
                    entry.place = "going"
                    free = free - 1
                else
                    local line = entry.pick == "b" and 3 or status == "s" and 2 or 1
                    table.insert(lines[line], entry)
                end
            end
        end
        local queue = 0
        for number, line in ipairs(lines) do
            table.sort(line, ByJoinTime)
            for _, entry in ipairs(line) do
                if number == 1 and (isOpen or free > 0) then
                    entry.place = "going"
                    free = free - 1
                else
                    queue = queue + 1
                    entry.place = "standby"
                    entry.queue = queue
                end
            end
        end
    end
end

-- Which other characters of someone's player could come, by name.
function Raids.OthersComing(roster, name)
    local others, main = {}, ns.Members.MainOf(name)
    for _, entry in ipairs(roster) do
        if entry.name ~= name and entry.place ~= "no" and ns.Members.MainOf(entry.name) == main then
            table.insert(others, entry.name)
        end
    end
    table.sort(others)
    return others
end

-- Everyone who answered, in display order. Each entry has:
--   signup, name, pick
--   place     "going", "standby", "maybe" or "no"
--   queue     position in the standby line for their role
--   outdated  true if they answered before the time changed
--   others    names of the same player's other characters that could come too, or nil
function Raids.Roster(raid)
    local roster = {}
    for _, signup in ipairs(Store.List("S", raid.id)) do
        table.insert(roster, {
            signup = signup,
            name = signup.a,
            pick = raid.d.pk[signup.a],
            joined = math.min(signup.d.t or signup.r, signup.r),
            outdated = signup.d.at ~= raid.d.s,
        })
    end
    AssignPlaces(raid, roster)
    for _, entry in ipairs(roster) do
        local others = entry.place ~= "no" and Raids.OthersComing(roster, entry.name) or {}
        entry.others = others[1] and others or nil
    end
    table.sort(roster, function(a, b)
        if a.place ~= b.place then return PLACE_ORDER[a.place] < PLACE_ORDER[b.place] end
        local first, second = a.signup.d.ro, b.signup.d.ro
        if first ~= second then return ROLE_ORDER[first] < ROLE_ORDER[second] end
        if a.queue ~= b.queue then return a.queue < b.queue end
        return a.name < b.name
    end)
    return roster
end

-- Our own roster entry, or nil if we haven't answered.
function Raids.MyPlace(raid)
    if not Raids.MySignup(raid) then return nil end
    for _, entry in ipairs(Raids.Roster(raid)) do
        if entry.name == ns.me then return entry end
    end
end

function Raids.MyPlaceText(raid)
    local entry = Raids.MyPlace(raid)
    if not entry then return "" end
    if entry.place == "going" then return "|cff40ff40Going|r" end
    if entry.place == "standby" then return "|cffff8040Standby|r" end
    return entry.place == "maybe" and "|cffffd100Maybe|r" or "|cff888888Not going|r"
end

-- [role] = { filled, wanted, open, standby }
function Raids.Slots(raid)
    local slots = {}
    for _, role in ipairs(Raids.ROLES) do
        slots[role.key] = { filled = 0, wanted = raid.d[role.key], standby = 0 }
    end
    for _, entry in ipairs(Raids.Roster(raid)) do
        local slot = slots[entry.signup.d.ro]
        if entry.place == "going" then
            slot.filled = slot.filled + 1
        elseif entry.place == "standby" then
            slot.standby = slot.standby + 1
        end
    end
    for _, slot in pairs(slots) do
        slot.open = math.max(0, slot.wanted - slot.filled)
    end
    return slots
end

function Raids.OpenText(raid)
    local slots, parts, standby = Raids.Slots(raid), {}, 0
    for _, role in ipairs(Raids.ROLES) do
        local open = slots[role.key].open
        standby = standby + slots[role.key].standby
        if open > 0 then
            table.insert(parts, ("%d %s"):format(open, open == 1 and role.name:lower() or role.plural))
        end
    end
    if parts[1] then return "Needs " .. table.concat(parts, ", ") end
    return standby > 0 and ("All spots filled, %d on standby"):format(standby) or "All spots filled"
end

-- The week around a time, as seven days of { time (noon), raids, isToday, canPlan }.
function Raids.Week(anchor)
    -- Working from noon keeps the date right across daylight saving changes.
    local function Noon(timestamp)
        local day = date("*t", timestamp)
        return time({ year = day.year, month = day.month, day = day.day, hour = 12 }), day.wday
    end
    local byDate = {}
    for _, raid in ipairs(Raids.List()) do
        local key = date("%Y%m%d", raid.d.s)
        byDate[key] = byDate[key] or {}
        table.insert(byDate[key], raid)
    end

    local noon, weekday = Noon(anchor)
    local offset = (weekday - (CALENDAR_FIRST_WEEKDAY or 1)) % 7
    local today, latest = date("%Y%m%d", ns.Now()), ns.Now() + (Raids.MAX_DAYS_AHEAD - 1) * ns.DAY
    local days = {}
    for index = 0, 6 do
        local dayTime = Noon(noon + (index - offset) * ns.DAY)
        local key = date("%Y%m%d", dayTime)
        table.insert(days, {
            time = dayTime,
            raids = byDate[key] or {},
            isToday = key == today,
            canPlan = key >= today and dayTime <= latest,
        })
    end
    return days
end

local function GroupMembers()
    local members = {}
    local isRaid = IsInRaid()
    for index = 1, GetNumGroupMembers() do
        local name, second = UnitName((isRaid and "raid" or "party") .. index)
        if name and not issecretvalue(name) and not issecretvalue(second) then
            members[name] = true
            if second and second ~= "" then members[name .. " " .. second] = true end
        end
    end
    return members
end

-- Invites confirmed players, or everyone with a spot if nobody has been confirmed.
-- People on standby are never invited; confirm them first.
-- A party only holds five, so the first click fills it and the next one makes it a raid.
function Raids.InviteRoster(raid)
    if InCombatLockdown() then
        ns.Print("You can't invite the roster in combat.")
        return
    end
    if IsInGroup() and not UnitIsGroupLeader("player") then
        ns.Print("Only the group leader can invite the roster.")
        return
    end
    local coming, confirmed, members = {}, {}, GroupMembers()
    for _, entry in ipairs(Raids.Roster(raid)) do
        if entry.place == "going" and entry.name ~= ns.me then
            local list = entry.pick == "c" and confirmed or coming
            table.insert(list, entry.name)
        end
    end
    local names = {}
    for _, name in ipairs(confirmed[1] and confirmed or coming) do
        if not members[name] then table.insert(names, name) end
    end
    if not names[1] then
        ns.Print("There is nobody left to invite.")
        return
    end

    local function Invite(count)
        for index = 1, math.min(count, #names) do
            C_PartyInfo.InviteUnit(names[index])
        end
    end
    local space = 5 - math.max(1, GetNumGroupMembers())
    if IsInRaid() then
        Invite(#names)
    elseif #names <= space then
        Invite(#names)
    elseif IsInGroup() then
        C_PartyInfo.ConvertToRaid()
        C_Timer.After(1, function()
            if IsInRaid() then
                Invite(#names)
            else
                ns.Print("The party didn't become a raid group. Convert it, then try again.")
            end
        end)
    else
        Invite(space)
        ns.Print("Invited the first few. Click Invite roster again once someone has joined.")
    end
end
