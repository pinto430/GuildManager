-- Raid lockouts: which raids a character is saved to, and when that ends.
--
-- Every raid resets once a week, at the same time for a whole region. Each raid has its own
-- lockout, per character. The game tells us our own; they are shared in the member record.
-- Someone who is saved can still go back into the same run, so nothing here is forbidden,
-- only pointed out. See docs/raids.md for sources.
local _, ns = ...

local Lockouts = {}
ns.Lockouts = Lockouts

local Store, Profiles, Raids, Dates = ns.Store, ns.Profiles, ns.Raids, ns.Dates

local WEEK = 7 * ns.DAY
local HOUR = 60 * 60

local own -- [raid key] = lock as in Clean, or nil until the game has told us

local keyByMap = {}
for _, raid in ipairs(Profiles.RAIDS) do keyByMap[raid.map] = raid.key end

-- The game gives the seconds left, which jitters. Resets are on the hour.
local function ToHour(timestamp)
    return math.floor(timestamp / HOUR + 0.5) * HOUR
end

-- The shared form: a list of { r raid key, u until, i the run's ID, b bosses killed }, in the
-- order of Profiles.RAIDS. An empty list means not saved, nil that it isn't known.
function Lockouts.Clean(list)
    if type(list) ~= "table" then return nil end
    local byKey, clean = {}, {}
    for index = 1, #Profiles.RAIDS do
        local lock = type(list[index]) == "table" and list[index]
        local ends = lock and ns.CleanInteger(lock.u, 1, 2 ^ 40)
        if ends and type(lock.r) == "string" then
            byKey[lock.r] = {
                r = lock.r, u = ends, i = ns.CleanInteger(lock.i, 0, 2 ^ 40) or 0,
                b = ns.CleanInteger(lock.b, 0, 40) or 0,
            }
        end
    end
    for _, raid in ipairs(Profiles.RAIDS) do
        if byKey[raid.key] then table.insert(clean, byKey[raid.key]) end
    end
    return clean
end

-- Our own locks to share, or nil if the game hasn't told us yet.
function Lockouts.Mine()
    if not own then return nil end
    local list = {}
    for _, raid in ipairs(Profiles.RAIDS) do
        local lock = own[raid.key]
        if lock and lock.u > ns.Now() then table.insert(list, lock) end
    end
    return list
end

-- Text that changes when a list does.
function Lockouts.Signature(list)
    local parts = {}
    for _, lock in ipairs(list or {}) do
        table.insert(parts, ("%s/%.0f/%.0f/%.0f"):format(lock.r, lock.u, lock.i, lock.b))
    end
    return list and table.concat(parts, ",") or "unknown"
end

-- Someone's locks that haven't ended, or nil if unknown.
function Lockouts.Of(name)
    local record = Store.Get(name .. "/member")
    local list = name == ns.me and Lockouts.Mine() or record and not record.x and record.d.k
    if not list then return nil end
    local active = {}
    for _, lock in ipairs(list) do
        if lock.u > ns.Now() then table.insert(active, lock) end
    end
    return active
end

-- Someone's locks as text, such as "Hyjal Summit (8 bosses)".
function Lockouts.Describe(name)
    local locks, parts = Lockouts.Of(name), {}
    if not locks then return "|cff888888Not shared yet|r" end
    for _, lock in ipairs(locks) do
        table.insert(parts, ("%s (%d boss%s)"):format(Profiles.Raid(lock.r).name, lock.b, lock.b == 1 and "" or "es"))
    end
    return parts[1] and table.concat(parts, ", ") or "|cff888888Nothing this week|r"
end

-- Weekly reset ---------------------------------------------------------------------------

local function NextReset()
    local seconds = C_DateAndTime.GetSecondsUntilWeeklyReset()
    if not seconds or issecretvalue(seconds) or seconds <= 0 or seconds > WEEK then return nil end
    return ToHour(ns.Now() + seconds)
end

-- When raids reset on the day of the given time, or nil if they don't that day.
function Lockouts.ResetOn(timestamp)
    local reset = NextReset()
    if not reset then return nil end
    reset = reset + math.floor((timestamp - reset) / WEEK + 0.5) * WEEK
    return Dates.IsSameDay(reset, timestamp) and reset or nil
end

local function IsSameWeek(a, b)
    local reset = NextReset()
    return reset ~= nil and math.floor((a - reset) / WEEK) == math.floor((b - reset) / WEEK)
end

-- Checks ---------------------------------------------------------------------------------

local function LockAt(name, raid)
    for _, lock in ipairs(Lockouts.Of(name) or {}) do
        if lock.r == raid.d.pf and lock.u > raid.d.s then return lock end
    end
end

-- Another leader's raid of the same kind that someone signed up for before the next reset.
-- With the same leader it's most likely a second evening for the same run.
local function OtherSignup(name, raid)
    for _, other in ipairs(Raids.List()) do
        if other.id ~= raid.id and other.d.pf == raid.d.pf and other.a ~= raid.a
            and IsSameWeek(other.d.s, raid.d.s) then
            local signup = Store.Get(other.id .. ":" .. name)
            if signup and not signup.x and signup.d.st == "y" then return other end
        end
    end
end

-- Why a character may not be able to join a raid, or nil. Raids without a profile aren't
-- checked, as there's no telling which raid they are.
function Lockouts.Problem(name, raid)
    local profile = Profiles.Raid(raid.d.pf)
    if not profile then return nil end
    local lock, leader = LockAt(name, raid), LockAt(raid.a, raid)
    if lock and name == raid.a then
        return ("Saved to %s until %s, so this raid can only continue that run.")
            :format(profile.name, ns.FormatTime(lock.u))
    elseif lock and not (leader and leader.i == lock.i) then
        return ("Saved to %s until %s."):format(profile.name, ns.FormatTime(lock.u))
    end
    local other = not lock and OtherSignup(name, raid)
    if other then
        return ("Also signed up for %s on %s, in the same lockout."):format(other.d.t, ns.FormatTime(other.d.s))
    end
end

-- Our own --------------------------------------------------------------------------------

local function Read()
    local found = {}
    for index = 1, GetNumSavedInstances() do
        local _, id, left, _, isLocked, _, _, _, _, _, _, killed, _, map = GetSavedInstanceInfo(index)
        if issecretvalue(id) or issecretvalue(left) or issecretvalue(isLocked) or issecretvalue(killed)
            or issecretvalue(map) then return end
        local key = map and keyByMap[map]
        if key and isLocked and left > 0 then
            found[key] = { r = key, u = ToHour(ns.Now() + left), i = id or 0, b = killed or 0 }
        end
    end
    own = found
    ns.Soon(2, ns.Members.Share)
    ns.Fire("changed")
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("ENCOUNTER_END")
events:RegisterEvent("UPDATE_INSTANCE_INFO")
events:SetScript("OnEvent", function(_, event)
    if event == "UPDATE_INSTANCE_INFO" then
        if ns.me then Read() end
    else
        ns.Soon(5, RequestRaidInfo) -- answered by UPDATE_INSTANCE_INFO
    end
end)
