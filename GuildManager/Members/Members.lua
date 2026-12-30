-- One shared record per character: level, item level, specs, attunements and dungeon keys.
--
-- The player chooses the specs, in the setup wizard. The rest is read from the game.
local _, ns = ...

local Members = {}
ns.Members = Members

local Store, Permissions, Profiles = ns.Store, ns.Permissions, ns.Profiles

local LIFETIME = 90 * ns.DAY -- characters not played for this long drop off the list
local RENEW_BELOW = 60 * ns.DAY
local QUIET_INTERVAL = 15 * 60 -- level and gear changes are shared at most this often
local READ_DELAY = 8
local ATTENDANCE_DAYS = 30

-- An attunement is having its item. Item IDs were checked against Wowhead's Forever pages,
-- what they open against community guides (December 2026). Keys are shared with other
-- members, so never change or reuse one.
Members.ATTUNEMENTS = {
    { key = "onyxia", place = "Onyxia's Lair", i = 16309, n = "Drakefire Amulet", isRaid = true },
    { key = "ubrs", place = "Upper Blackrock Spire", i = 12344, n = "Seal of Ascension" },
    { key = "dalaran", place = "City of Dalaran", i = 277507, n = "Dalaran Sewer Key" },
    { key = "scholo", place = "Scholomance", i = 13704, n = "Skeleton Key" },
    { key = "strat", place = "Stratholme, service gate", i = 12382, n = "Key to the City" },
    { key = "dm", place = "Dire Maul, west and north", i = 18249, n = "Crescent Key" },
    { key = "sm", place = "Scarlet Monastery", i = 7146, n = "The Scarlet Key" },
}

-- Contents: c class, l level, i item level (equipped), s primary spec, o secondary
--   spec, a list of attunement keys, m the player's main if this is an alt. The specs are
--   nil until chosen. g is true if they record combat logs in raids. k raid lockouts, see
--   Lockouts.lua. 0.4.0 drops m, g and k when it passes a record on.
Store.DefineKind("M", false, function(data)
    local level = ns.CleanInteger(data.l, 1, 999)
    if not level then return nil end
    local clean = { l = level, i = ns.CleanInteger(data.i, 0, 9999) or 0, a = {} }
    local main = ns.CleanText(data.m, 80)
    clean.m = main ~= "" and main or nil
    clean.g = data.g == true or nil
    clean.k = ns.Lockouts.Clean(data.k)
    clean.c = type(data.c) == "string" and data.c:match("^%u+$") and data.c:sub(1, 20) or nil
    local primary, off = Profiles.Spec(data.s), Profiles.Spec(data.o)
    clean.s = primary and primary.class == clean.c and primary.key or nil
    clean.o = off and off.class == clean.c and off ~= primary and off.key or nil
    local has = {}
    for index = 1, type(data.a) == "table" and #Members.ATTUNEMENTS or 0 do
        if type(data.a[index]) == "string" then has[data.a[index]] = true end
    end
    for _, attunement in ipairs(Members.ATTUNEMENTS) do
        if has[attunement.key] then table.insert(clean.a, attunement.key) end
    end
    return clean
end)

-- Mains and alts -------------------------------------------------------------------------
--
-- Each alt names its main. Anyone can claim to be someone's alt, so this only changes what is
-- shown. Never use it to decide what someone may do.

local links, linkedAt -- worked out once per frame, as lists ask for every row

-- Follows alts to their main, as the main may since have become an alt too. While a changed
-- main hasn't reached all characters they can point in a circle; then everyone picks the
-- first by name.
local function FindMain(name, claims)
    local seen = {}
    while claims[name] do
        if seen[name] then
            local first, other = name, claims[name]
            while other ~= name do
                if other < first then first = other end
                other = claims[other]
            end
            return first
        end
        seen[name] = true
        name = claims[name]
    end
    return name
end

-- { mains = { [name] = main }, people = { [main] = names, the main first } }
local function Links()
    if links and linkedAt == GetTime() then return links end
    local claims = {}
    links, linkedAt = { mains = {}, people = {} }, GetTime()
    for _, record in ipairs(Store.List("M")) do
        local main = record.d.m
        if main and main ~= record.a and Permissions.IsMember(record.a) and Permissions.IsMember(main) then
            claims[record.a] = main
        end
    end
    for name in pairs(claims) do
        local main = FindMain(name, claims)
        links.people[main] = links.people[main] or { main }
        links.mains[name] = main
        if name ~= main then table.insert(links.people[main], name) end
    end
    for main, names in pairs(links.people) do
        table.sort(names, function(a, b)
            if (a == main) ~= (b == main) then return a == main end
            return a < b
        end)
    end
    return links
end
ns.On("changed", function() links = nil end)

-- The player's main, which is the name itself for a main or a character that isn't linked.
function Members.MainOf(name)
    return Links().mains[name] or name
end

-- The main if this is an alt, or nil.
function Members.AltOf(name)
    local main = Members.MainOf(name)
    return main ~= name and main or nil
end

-- The names of all characters of the same player, the main first.
function Members.Characters(name)
    return Links().people[Members.MainOf(name)] or { name }
end

-- The character this player is on now: the one asked for if possible. Nil if offline.
function Members.OnlineAs(name)
    if Permissions.IsOnline(name) then return name end
    for _, other in ipairs(Members.Characters(name)) do
        if Permissions.IsOnline(other) then return other end
    end
end

-- Online players first, whichever character they are on, then by name.
function Members.SortByOnline(records)
    local isOnline = {}
    for _, record in ipairs(records) do isOnline[record.a] = Members.OnlineAs(record.a) ~= nil end
    table.sort(records, function(a, b)
        if isOnline[a.a] ~= isOnline[b.a] then return isOnline[a.a] end
        return a.a < b.a
    end)
end

-- Reading ------------------------------------------------------------------------------

function Members.Has(data, key)
    for _, owned in ipairs(data.a) do
        if owned == key then return true end
    end
    return false
end

-- filter: "all", a role (either spec), or "+" / "-" and an attunement key.
local function Fits(data, filter)
    if filter == "all" then return true end
    local sign, key = filter:match("^([+-])(.+)$")
    if sign then return Members.Has(data, key) == (sign == "+") end
    local main, off = Profiles.Spec(data.s), Profiles.Spec(data.o)
    return main ~= nil and main.role == filter or off ~= nil and off.role == filter
end

-- Characters members shared: those online first, then by name. The search looks at names,
-- also of the main, and specs, which include the class.
function Members.List(filter, search)
    local list, text = {}, search:lower()
    for _, record in ipairs(Store.List("M")) do
        local main, off = Profiles.Spec(record.d.s), Profiles.Spec(record.d.o)
        local words = table.concat({
            record.a, record.d.c or "", main and main.name or "", off and off.name or "", Members.AltOf(record.a) or "",
        }, "\n")
        if Permissions.IsMember(record.a) and Fits(record.d, filter) and words:lower():find(text, 1, true) then
            table.insert(list, record)
        end
    end
    Members.SortByOnline(list)
    return list
end

-- The same characters grouped by player: { { record of the main, alts = { records } } }.
-- Without a record of the main, the first alt takes its place.
function Members.People()
    local people, byMain = {}, {}
    for _, record in ipairs(Members.List("all", "")) do
        local main = Members.MainOf(record.a)
        local person = byMain[main]
        if not person then
            person = { record = record, alts = {} }
            byMain[main] = person
            table.insert(people, person)
        elseif record.a == main then
            table.insert(person.alts, 1, person.record)
            person.record = record
        else
            table.insert(person.alts, record)
        end
    end
    return people
end

-- For someone's sign-up: their spec for that role, and the dual spec they could switch to
-- if it has another role. Either is nil if they haven't shared one.
function Members.SpecsFor(name, role)
    local record = Store.Get(name .. "/member")
    if not record or record.x then return nil, nil end
    local match, other
    for _, key in ipairs({ record.d.s or "", record.d.o or "" }) do
        local spec = Profiles.Spec(key)
        if spec and spec.role == role then
            match = match or spec
        elseif spec then
            other = other or spec
        end
    end
    return match, other
end

-- Whether someone turned on recording combat logs in raids.
function Members.RecordsLog(name)
    local record = Store.Get(name .. "/member")
    return record ~= nil and not record.x and record.d.g == true
end

-- How many recently recorded guild raids someone was in, out of how many, and over how many days.
function Members.Attendance(name)
    local attended, total = 0, 0
    for _, record in ipairs(ns.History.List()) do
        if record.d.s >= ns.Now() - ATTENDANCE_DAYS * ns.DAY then
            total = total + 1
            for _, member in ipairs(record.d.m) do
                if member.n == name then
                    attended = attended + 1
                    break
                end
            end
        end
    end
    return attended, total, ATTENDANCE_DAYS
end

-- Our own --------------------------------------------------------------------------------

-- Bags and bank, and the key ring in case the count leaves it out.
local function HasItem(itemID)
    if C_Item.GetItemCount(itemID, true) > 0 then return true end
    local ring = Enum.BagIndex.Keyring
    for slot = 1, C_Container.GetContainerNumSlots(ring) do
        if C_Container.GetContainerItemID(ring, slot) == itemID then return true end
    end
    return false
end

-- The main chosen on this WoW account for this guild, or nil if the characters aren't linked.
function Members.OwnMain()
    local main = ns.guildKey and ns.db.mains[ns.guildKey]
    return main and Permissions.IsMember(main) and main or nil
end

-- What we share about our character, read now.
function Members.Mine()
    local specs = Profiles.OwnSpecs()
    local _, equipped = GetAverageItemLevel()
    local data = {
        c = ns.myClass, l = UnitLevel("player"), i = math.floor(equipped or 0), s = specs.s, o = specs.o, a = {},
    }
    local main = Members.OwnMain()
    if main ~= ns.me then data.m = main end
    data.g = ns.db.recordCombatLog or nil
    -- The game takes a moment to tell. Until then, keep what we shared before.
    local old = ns.me and Store.Get(ns.me .. "/member")
    data.k = ns.Lockouts.Mine() or old and old.d.k
    for _, attunement in ipairs(Members.ATTUNEMENTS) do
        if HasItem(attunement.i) then table.insert(data.a, attunement.key) end
    end
    return data
end

-- "now" if something important changed, "later" for level, gear and lost keys.
local function Compare(old, new)
    if old.s ~= new.s or old.o ~= new.o or old.c ~= new.c or old.m ~= new.m or old.g ~= new.g
        or ns.Lockouts.Signature(old.k) ~= ns.Lockouts.Signature(new.k) then return "now" end
    for _, key in ipairs(new.a) do
        if not Members.Has(old, key) then return "now" end
    end
    if old.l ~= new.l or old.i ~= new.i or #old.a ~= #new.a then return "later" end
end

local sharePending = false

function Members.Share()
    if not ns.me or not Store.IsOpen() then return end
    local data = Members.Mine()
    local id = ns.me .. "/member"
    local old, now = Store.Get(id), ns.Now()
    if old and not old.x and old.e > now + RENEW_BELOW then
        local change = Compare(old.d, data)
        if not change then return end
        local wait = old.r + QUIET_INTERVAL - now
        if change == "later" and wait > 0 then
            if not sharePending then
                sharePending = true
                C_Timer.After(wait, function()
                    sharePending = false
                    Members.Share()
                end)
            end
            return
        end
    end
    Store.Put("M", id, nil, data, now + LIFETIME)
end

-- which: "s" for the primary spec or "o" for the secondary. An empty key clears it.
function Members.ChooseSpec(which, key)
    local specs, spec = Profiles.OwnSpecs(), Profiles.Spec(key)
    specs[which] = spec and spec.class == ns.myClass and key or nil
    if specs.o == specs.s then specs.o = nil end
    Members.Share()
    ns.Fire("changed")
end

-- Links all characters on this account to a main, by its name in any case. The others follow
-- when they log in. An empty name unlinks them. Returns false if no guild member has that name.
function Members.ChooseMain(text)
    if not ns.guildKey then return false end
    local name = text ~= "" and Permissions.FindMember(text) or nil
    if text ~= "" and not name then return false end
    ns.db.mains[ns.guildKey] = name
    Members.Share()
    ns.Fire("changed")
    return true
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_LEVEL_UP")
events:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
events:RegisterEvent("BAG_UPDATE_DELAYED")
events:SetScript("OnEvent", function() ns.Soon(READ_DELAY, Members.Share) end)
