-- Reads the dates and times people type, and shows times. All of them are in the player's own time
-- unless they say server time.
local _, ns = ...

local Dates = {}
ns.Dates = Dates

local MONTHS = { "jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec" }
local MONTH_LENGTHS = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
local WEEKDAYS = { "sun", "mon", "tue", "wed", "thu", "fri", "sat" }

-- The number of a month or weekday from its name, or the start of it (at least 3 letters).
local function Find(names, word)
    for index, name in ipairs(names) do
        if #word >= 3 and word:sub(1, 3) == name then return index end
    end
end

-- Noon, so a day keeps its date across daylight saving changes. nil if there's no such day.
local function Noon(year, month, day)
    if year < 2020 or year > 2100 or month < 1 or month > 12 then return nil end
    local isLeap = year % 4 == 0 and (year % 100 ~= 0 or year % 400 == 0)
    local length = month == 2 and isLeap and 29 or MONTH_LENGTHS[month]
    if day < 1 or day > length then return nil end
    return time({ year = year, month = month, day = day, hour = 12 })
end

function Dates.NoonOf(timestamp)
    local day = date("*t", timestamp)
    return Noon(day.year, day.month, day.day)
end

-- Same time of day, some days later or earlier.
function Dates.AddDays(noon, days)
    return Dates.NoonOf(noon + days * ns.DAY)
end

-- How many days into the week a day is, as weeks start in the player's calendar. 0 to 6.
function Dates.DayOfWeek(timestamp)
    return (date("*t", timestamp).wday - (CALENDAR_FIRST_WEEKDAY or 1)) % 7
end

-- Noon on the first day of a month, some months after the given day's.
function Dates.MonthStart(timestamp, months)
    local day = date("*t", timestamp)
    local index = day.year * 12 + day.month - 1 + months
    return Noon(math.floor(index / 12), index % 12 + 1, 1)
end

function Dates.IsSameDay(a, b)
    return date("%Y%m%d", a) == date("%Y%m%d", b)
end

-- "30 Dec", in words that ParseDate understands.
function Dates.Text(timestamp)
    local day = date("*t", timestamp)
    return ("%d %s"):format(day.day, (MONTHS[day.month]:gsub("^%l", string.upper)))
end

-- Understands "30 Dec", "Dec 30", either with a year, "2026-12-30", weekdays, "today" and
-- "tomorrow". Without a year it's the next such day. Returns noon of that day, or nil.
function Dates.Parse(text)
    text = strtrim(text):lower()
    local today = Dates.NoonOf(ns.Now())
    if text == "today" then return today end
    if text == "tomorrow" then return Dates.AddDays(today, 1) end
    local year, month, day = text:match("^(%d%d%d%d)%-(%d%d?)%-(%d%d?)$")
    if year then return Noon(tonumber(year), tonumber(month), tonumber(day)) end

    local weekday = text:match("^%a+$") and Find(WEEKDAYS, text)
    if weekday then return Dates.AddDays(today, (weekday - date("*t", today).wday) % 7) end

    -- A weekday in front is fine, but the date decides.
    local rest = text:gsub("[,%.]", " ") .. " "
    for _, ending in ipairs({ "st", "nd", "rd", "th" }) do
        rest = rest:gsub("(%d)" .. ending .. "%s", "%1 ")
    end
    local first, after = rest:match("^%s*(%a+)%s+(.+)$")
    if first and Find(WEEKDAYS, first) then rest = after end
    local dayText, monthText, yearText = rest:match("^%s*(%d%d?)%s*(%a+)%s*(%d*)%s*$")
    if not dayText or not Find(MONTHS, monthText) then
        monthText, dayText, yearText = rest:match("^%s*(%a+)%s*(%d%d?)%s*(%d*)%s*$")
    end
    local number = monthText and Find(MONTHS, monthText)
    if not number then return nil end
    if yearText ~= "" then
        return #yearText == 4 and Noon(tonumber(yearText), number, tonumber(dayText)) or nil
    end
    local thisYear = date("*t", today).year
    local noon = Noon(thisYear, number, tonumber(dayText))
    if noon and noon >= today then return noon end
    return Noon(thisYear + 1, number, tonumber(dayText))
end

-- Understands "20:00", "20.00", "2000", "20", "8pm" and "8:30 pm". Returns hour and minute, or nil.
function Dates.ParseTime(text)
    text = text:lower():gsub("%s", "")
    local digits, suffix = text:match("^([%d:%.]+)([ap]?)m?$")
    if not digits or text:match("m$") and suffix == "" then return nil end
    local hour, minute = digits:match("^(%d%d?)[:%.](%d%d)$")
    if not hour then hour, minute = digits:match("^(%d%d?)(%d%d)$") end
    if not hour then hour, minute = digits:match("^%d%d?$"), 0 end
    hour, minute = tonumber(hour), tonumber(minute)
    if not hour or minute > 59 then return nil end
    if suffix ~= "" then
        if hour < 1 or hour > 12 then return nil end
        hour = hour % 12 + (suffix == "p" and 12 or 0)
    end
    if hour > 23 then return nil end
    return hour, minute
end

-- The moment at a time on the day of the given noon.
function Dates.At(noon, hour, minute)
    local day = date("*t", noon)
    return time({ year = day.year, month = day.month, day = day.day, hour = hour, min = minute })
end

-- Showing times ---------------------------------------------------------------------------

function ns.FormatTime(timestamp)
    return date("%a %b %d, %H:%M", timestamp)
end

-- How far server time is ahead of our own clock, in seconds. nil if the game can't say.
-- Comparing the two clocks now, instead of storing time zones, stays right when both
-- change to daylight saving time. If only one does, times after that are an hour off
-- until it happens.
local function ServerShift()
    local now, onServer = ns.Now(), C_DateAndTime.GetServerTimeLocal()
    if not onServer or math.abs(onServer - now) > ns.DAY then return nil end
    local here, utc = date("*t", now), date("!*t", now)
    local days = here.yday - utc.yday
    if here.year ~= utc.year then days = here.year > utc.year and 1 or -1 end
    local ahead = days * ns.DAY + (here.hour - utc.hour) * 3600 + (here.min - utc.min) * 60
    -- Time zones are whole quarter hours; this removes small clock differences.
    return math.floor((onServer - now - ahead) / 900 + 0.5) * 900
end

-- Server time as "23:00", or "Mon 02:00" if it's another day there. nil if unknown.
function ns.FormatServerTime(timestamp)
    local shift = ServerShift()
    if not shift then return nil end
    local moved = timestamp + shift
    local isSameDay = date("%Y%m%d", moved) == date("%Y%m%d", timestamp)
    return date(isSameDay and "%H:%M" or "%a %H:%M", moved)
end

-- A raid's start in our own time and in server time.
function ns.FormatRaidTime(timestamp)
    local server = ns.FormatServerTime(timestamp)
    return ("%s your time%s"):format(ns.FormatTime(timestamp),
        server and (" (%s server time)"):format(server) or "")
end

-- For past dates, where the year matters.
function ns.FormatDate(timestamp)
    return date("%a %b %d %Y, %H:%M", timestamp)
end
