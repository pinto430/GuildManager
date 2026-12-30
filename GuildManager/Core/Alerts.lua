-- Chat messages about new raids, listings and replies.
local _, ns = ...

local CATCH_UP_DELAY = 5

local caughtUp = { R = 0, L = 0 }
local summaryPending = false

local function Plural(count, word)
    return ("%d new %s%s"):format(count, word, count == 1 and "" or "s")
end

local function PrintSummary()
    summaryPending = false
    local parts = {}
    if caughtUp.R > 0 then table.insert(parts, Plural(caughtUp.R, "raid")) end
    if caughtUp.L > 0 then table.insert(parts, Plural(caughtUp.L, "sale or request")) end
    caughtUp.R, caughtUp.L = 0, 0
    if parts[1] then
        ns.Print(table.concat(parts, " and ") .. " while you were away. Type /gman to look.")
    end
end

local function DescribeNew(record)
    local data = record.d
    if record.k == "R" then
        return ("%s is planning %s, %s."):format(record.a, data.t, ns.FormatRaidTime(data.s))
    elseif record.k == "L" then
        if ns.Market.IsGuildRequest(record) then
            return ("Guild request from %s: %s x%d."):format(record.a, data.it.n, data.it.q)
        end
        local action = data.ty == "s" and "is selling" or "is looking for"
        return ("%s %s %s x%d."):format(record.a, action, data.it.n, data.it.q)
    end
    local parent = ns.Store.Get(record.p)
    if not parent or parent.x or parent.a ~= ns.me then return nil end
    if record.k == "S" then
        return ("%s answered for %s: %s, %s."):format(record.a, parent.d.t,
            ns.Raids.STATUS_NAMES[data.st], ns.Raids.Role(data.ro).name)
    end
    return ("%s claimed %s x%d. See the Market tab."):format(record.a, parent.d.it.n, data.q)
end

-- Tells us when we move between standby and a spot. Places are saved, so this also works
-- for changes made while we were offline.
local PLACE_DELAY = 3 -- several sign-ups can arrive together
local placeCheckPending = false

local function CheckPlaces()
    placeCheckPending = false
    if not ns.Store.IsOpen() then return end
    local before, now = ns.db.places[ns.me] or {}, {}
    for _, raid in ipairs(ns.Raids.List()) do
        local entry = ns.Raids.MyPlace(raid)
        if entry then
            local old = before[raid.id]
            now[raid.id] = { place = entry.place, revision = entry.signup.r }
            -- A new revision means we changed our own answer, which is no surprise.
            if ns.db.alerts and old and old.revision == entry.signup.r and old.place ~= entry.place then
                if entry.place == "going" then
                    ns.Print(("You moved up from standby and now have a spot in %s, %s."):format(
                        raid.d.t, ns.FormatRaidTime(raid.d.s)))
                elseif entry.place == "standby" then
                    ns.Print(("You are now on standby for %s, %s."):format(
                        raid.d.t, ns.FormatRaidTime(raid.d.s)))
                end
            end
        end
    end
    ns.db.places[ns.me] = now
end

ns.On("changed", function()
    if placeCheckPending then return end
    placeCheckPending = true
    C_Timer.After(PLACE_DELAY, CheckPlaces)
end)

-- isLive is true for changes made just now, false for ones we are catching up on.
ns.On("received", function(record, old, isLive)
    if not ns.db.alerts or record.x or record.a == ns.me then return end
    if old and not old.x then return end -- only new things, not edits
    if record.k == "R" and not ns.Permissions.Can(record.a, "raid") then return end
    if record.k == "L" and not ns.Market.IsAllowed(record) then return end
    if isLive then
        local text = DescribeNew(record)
        if text then ns.Print(text) end
    elseif caughtUp[record.k] then
        caughtUp[record.k] = caughtUp[record.k] + 1
        if not summaryPending then
            summaryPending = true
            C_Timer.After(CATCH_UP_DELAY, PrintSummary)
        end
    end
end)
