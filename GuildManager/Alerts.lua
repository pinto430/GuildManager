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
        return ("%s is planning %s, %s."):format(record.a, data.t, ns.FormatTime(data.s))
    elseif record.k == "L" then
        local action = data.ty == "s" and "is selling" or "is looking for"
        return ("%s %s %s x%d."):format(record.a, action, data.it.n, data.it.q)
    end
    local parent = ns.Store.Get(record.p)
    if not parent or parent.x or parent.a ~= ns.me then return nil end
    if record.k == "S" then
        return ("%s answered for %s: %s, %s."):format(record.a, parent.d.t,
            ns.Raids.STATUS_NAMES[data.st], ns.Raids.Role(data.ro).name)
    end
    return ("%s replied about %s (x%d)."):format(record.a, parent.d.it.n, data.q)
end

function ns.FormatTime(timestamp)
    return date("%a %b %d, %H:%M", timestamp)
end

-- isLive is true for changes made just now, false for ones we are catching up on.
ns.On("received", function(record, old, isLive)
    if not ns.db.alerts or record.x or record.a == ns.me then return end
    if old and not old.x then return end -- only new things, not edits
    if record.k == "R" and not ns.Permissions.CanCreateRaids(record.a) then return end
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
