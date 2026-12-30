-- The guild's own version of the raid defaults: what new raids require, and what is
-- recommended to each spec. Lists nobody changed come from Profiles.lua.
--
-- Records have one author, so everyone who edits a raid's profile has their own record with
-- the whole profile in it. The newest by someone with permission counts.
local _, ns = ...

local RaidProfiles = {}
ns.RaidProfiles = RaidProfiles

local Store, Profiles, Permissions, Raids = ns.Store, ns.Profiles, ns.Permissions, ns.Raids

local LIFETIME = 365 * ns.DAY
local RENEW_BELOW = 300 * ns.DAY
local RENEW_DELAY = 20

-- Contents: k the raid's key, c required items, s recommended items by spec.
-- A missing list means the default; an empty one means nothing.
Store.DefineKind("F", false, function(data)
    if type(data.k) ~= "string" or not Profiles.Raid(data.k) then return nil end
    local clean = { k = data.k, s = {} }
    if type(data.c) == "table" then clean.c = Raids.CleanItems(data.c) end
    for _, spec in ipairs(Profiles.SPECS) do
        local list = type(data.s) == "table" and data.s[spec.key]
        if type(list) == "table" then
            clean.s[spec.key] = Raids.CleanItems(list)
            for _, item in ipairs(clean.s[spec.key]) do item.f = nil end
        end
    end
    return clean
end, LIFETIME + ns.DAY)

local function Copy(items)
    local list = {}
    for _, item in ipairs(items) do
        table.insert(list, { i = item.i, n = item.n, q = item.q, f = item.f })
    end
    return list
end

-- The record that counts for a raid, or nil if nobody changed its defaults.
function RaidProfiles.Current(raidKey)
    local newest
    for _, record in ipairs(Store.List("F")) do
        if record.d.k == raidKey and Permissions.Can(record.a, "profile") then
            if not newest or record.r > newest.r or record.r == newest.r and record.id < newest.id then
                newest = record
            end
        end
    end
    return newest
end

function RaidProfiles.DefaultRequired(raidKey)
    return Profiles.RaidItems(Profiles.Raid(raidKey))
end

function RaidProfiles.DefaultRecommended(raidKey, specKey)
    return Profiles.Consumables(Profiles.Raid(raidKey), Profiles.Spec(specKey))
end

-- What a new raid requires.
function RaidProfiles.Required(raidKey)
    local record = RaidProfiles.Current(raidKey)
    return record and record.d.c and Copy(record.d.c) or RaidProfiles.DefaultRequired(raidKey)
end

-- What a spec is recommended to bring.
function RaidProfiles.Recommended(raidKey, specKey)
    local record = RaidProfiles.Current(raidKey)
    local list = record and record.d.s[specKey]
    return list and Copy(list) or RaidProfiles.DefaultRecommended(raidKey, specKey)
end

-- A copy to edit: { c = required or nil for the default, s = { [spec] = recommended } }.
function RaidProfiles.Draft(raidKey)
    local record, draft = RaidProfiles.Current(raidKey), { s = {} }
    if record then
        draft.c = record.d.c and Copy(record.d.c)
        for specKey, list in pairs(record.d.s) do draft.s[specKey] = Copy(list) end
    end
    return draft
end

function RaidProfiles.Save(raidKey, draft)
    if not Permissions.Can(ns.me, "profile") then return nil end
    return Store.Put("F", ns.me .. "/profile-" .. raidKey, nil, { k = raidKey, c = draft.c, s = draft.s },
        ns.Now() + LIFETIME)
end

-- Keeps our own profiles from expiring, as long as they are the ones that count.
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
local function Renew()
    if not Store.IsOpen() or not Permissions.IsReady() then return end
    for _, raid in ipairs(Profiles.RAIDS) do
        local record = RaidProfiles.Current(raid.key)
        if record and record.a == ns.me and record.e < ns.Now() + RENEW_BELOW then
            RaidProfiles.Save(raid.key, RaidProfiles.Draft(raid.key))
        end
    end
end
events:SetScript("OnEvent", function() ns.Soon(RENEW_DELAY, Renew) end)
