-- Draws what LogData read of a boss fight: a timeline, or how long buffs and debuffs were up. Every row of the list
-- is one strip along the same time axis.
local _, ns = ...

local UI, LogData = ns.UI, ns.LogData

local ROW = 30
local LEFT = 150 -- where the strips start
local WIDE, NARROW = 312, 236 -- of the strips. Uptimes have numbers behind them.
local STEPS = { 5, 10, 15, 30, 60, 120, 300, 600, 900, 1800, 3600 } -- seconds between labels of the axis
local COLORS = {
    damage = { 0.2, 0.55, 0.93 }, taken = { 0.91, 0.4, 0.14 }, healing = { 0, 0.66, 0.53 },
    health = { 0.04, 0.67, 0.14 }, power = { 0.6, 0.53, 0.94 }, cast = { 0.86, 0.6, 0.05 }, death = { 1, 0.2, 0.2 },
}

local function Number(value)
    return value >= 10000 and ("%.1fK"):format(value / 1000) or ("%.0f"):format(value)
end

local function Clock(seconds)
    return ("%d:%02d"):format(math.floor(seconds / 60), math.floor(seconds % 60))
end

-- Rows are reused for other items while scrolling, and so are their rectangles.
local function Clear(row)
    for _, mark in ipairs(row.marks) do mark:Hide() end
    row.used = 0
end

local function Mark(row, color, x, y, width, height)
    row.used = row.used + 1
    local mark = row.marks[row.used]
    if not mark then
        mark = row:CreateTexture(nil, "ARTWORK")
        row.marks[row.used] = mark
    end
    mark:SetColorTexture(color[1], color[2], color[3])
    mark:ClearAllPoints()
    mark:SetPoint("BOTTOMLEFT", LEFT + x, y)
    mark:SetSize(math.max(1, width), math.max(1, height))
    mark:Show()
end

-- One rectangle per run of columns with the same height, from 0 to 1.
local function DrawColumns(row, color, count, slot, height)
    local start, last = 1, height(1)
    for column = 2, count + 1 do
        local value = column <= count and height(column) or nil
        if value ~= last or column > count then
            if last and last > 0 then
                Mark(row, color, (start - 1) * slot, 3, (column - start) * slot, last * (ROW - 6))
            end
            start, last = column, value
        end
    end
end

local function BuildRow(chart)
    return function(row)
        row.marks = {}
        row.back = row:CreateTexture(nil, "BACKGROUND")
        row.back:SetPoint("BOTTOMLEFT", LEFT, 2)
        row.back:SetColorTexture(1, 1, 1, 0.05)
        row.name = UI.Line(row, "GameFontHighlightSmall")
        row.name:SetPoint("TOPLEFT", 6, -3)
        row.name:SetWidth(LEFT - 10)
        row.info = UI.Line(row, "GameFontDisableSmall")
        row.info:SetPoint("TOPLEFT", 6, -16)
        row.info:SetWidth(LEFT - 10)
        row.title = UI.Line(row, "GameFontNormal")
        row.title:SetPoint("BOTTOMLEFT", 6, 5)
        row.title:SetWidth(LEFT + WIDE - 10)
        row.share = UI.Label(row, "", "GameFontHighlightSmall")
        row.share:SetPoint("LEFT", LEFT + NARROW + 8, 0)
        row.times = UI.Label(row, "", "GameFontDisableSmall")
        row.times:SetPoint("LEFT", LEFT + NARROW + 46, 0)
        row:SetScript("OnEnter", function() chart:Point(row) end)
        row:SetScript("OnUpdate", function() if chart.pointed == row then chart:Move() end end)
        row:SetScript("OnLeave", function() chart:Point(nil) end)
    end
end

local function UpdateRow(chart)
    return function(row, item)
        local log, width = chart.log, chart.width
        local perSecond, color = width / log.l, COLORS[item.color]
        Clear(row)
        row.title:SetText(item.title or "")
        row.name:SetText(item.name or "")
        row.info:SetText(item.info or "")
        row.share:SetText(item.aura and item.aura.p .. "%" or "")
        row.times:SetText(item.aura and item.aura.c .. "x" or "")
        row.back:SetShown(not item.title)
        row.back:SetSize(width, ROW - 4)
        if item.values then
            local values, top = item.values, math.max(1, item.top)
            DrawColumns(row, color, #values, log.s * perSecond, function(column) return values[column] / top end)
        elseif item.levels then
            DrawColumns(row, color, #item.levels, log.s * perSecond, function(column)
                return LogData.Level(item.levels, column)
            end)
            for _, at in ipairs(item.deaths) do Mark(row, COLORS.death, at * perSecond - 1, 2, 3, ROW - 4) end
        elseif item.dots then
            for _, at in ipairs(item.dots) do
                Mark(row, color, math.min(width - 6, math.max(0, at * perSecond - 3)), ROW / 2 - 3, 6, 6)
            end
        elseif item.aura then
            local parts = item.aura.w
            for index = 1, #parts - 1, 2 do
                local from, to = math.min(log.l, parts[index]), math.min(log.l, parts[index + 1])
                Mark(row, color, from * perSecond, 8, (to - from) * perSecond - 1, ROW - 16)
            end
        end
    end
end

-- The numbers of one moment.
local function ShowMoment(log, column, isPower)
    local from = (column - 1) * log.s
    GameTooltip:SetText(log.s > 1 and Clock(from) .. " to " .. Clock(math.min(log.l, from + log.s)) or Clock(from))
    for _, line in ipairs({ { "Damage", log.d }, { "Damage taken", log.t }, { "Healing", log.h } }) do
        GameTooltip:AddDoubleLine(line[1], Number(line[2][column] or 0) .. " per second", 1, 1, 1, 1, 1, 1)
    end
    local players = {}
    for _, player in ipairs(log.p) do
        local level = LogData.Level(isPower and player.w or player.h, column)
        if level then table.insert(players, { n = player.n, level = level }) end
    end
    table.sort(players, function(a, b)
        if a.level ~= b.level then return a.level < b.level end
        return a.n < b.n
    end)
    if players[1] then GameTooltip:AddLine(isPower and "Lowest mana, rage or energy" or "Lowest health") end
    for index = 1, math.min(5, #players) do
        GameTooltip:AddDoubleLine(players[index].n, ("%.0f%%"):format(players[index].level * 100), 1, 1, 1, 1, 1, 1)
    end
    local hasTitle = false
    for _, ability in ipairs(log.a) do
        for _, at in ipairs(ability.t) do
            if math.floor(at / log.s) + 1 == column then
                if not hasTitle then GameTooltip:AddLine("Enemy abilities") end
                hasTitle = true
                GameTooltip:AddDoubleLine(ability.s, ability.n, 1, 1, 1, 0.6, 0.6, 0.6)
                break
            end
        end
    end
end

local function Highest(values)
    local highest = 0
    for _, value in ipairs(values) do highest = math.max(highest, value) end
    return highest
end

local function TimelineItems(log, isPower)
    local items = {}
    for _, line in ipairs({ { "Damage", log.d, "damage" }, { "Damage taken", log.t, "taken" },
        { "Healing", log.h, "healing" } }) do
        local top = Highest(line[2])
        table.insert(items, { name = line[1], info = "up to " .. Number(top) .. " per second", values = line[2],
            top = top, color = line[3] })
    end
    if log.p[1] then table.insert(items, { title = isPower and "Mana, rage or energy" or "Health, lowest first" }) end
    for _, player in ipairs(log.p) do
        table.insert(items, {
            name = player.n, levels = isPower and player.w or player.h, deaths = player.x,
            info = isPower and player.k or player.x[1] and "died at " .. Clock(player.x[1])
                or ("lowest %d%%"):format(player.m), color = isPower and "power" or "health",
        })
    end
    if log.a[1] then table.insert(items, { title = "Enemy abilities" }) end
    for _, ability in ipairs(log.a) do
        table.insert(items, { name = ability.s, info = ability.n, dots = ability.t, color = "cast" })
    end
    return items
end

-- isEnemy: for enemies, or else for players.
local function UptimeItems(log, isEnemy)
    local items = {}
    for _, unit in ipairs(log.u) do
        if (unit.b or false) == isEnemy then
            table.insert(items, { title = unit.n })
            for _, aura in ipairs(unit.r) do
                table.insert(items, { name = aura.s, aura = aura, unit = unit.n, color = aura.d and "taken" or "damage",
                    info = aura.f == "self" and "their own" or "from " .. aura.f })
            end
        end
    end
    return items
end

function ns.CreateLogChart(parent)
    local chart = CreateFrame("Frame", nil, parent)
    chart.axis = {}
    chart.list = UI.List(chart, ROW, BuildRow(chart), UpdateRow(chart))
    chart.list:SetPoint("TOPLEFT", 0, -20)
    chart.list:SetPoint("BOTTOMRIGHT")
    -- Above the rows, so that the line crosses them all.
    local above = CreateFrame("Frame", nil, chart)
    above:SetAllPoints(chart.list)
    above:SetFrameLevel(chart.list:GetFrameLevel() + 20)
    chart.cross = above:CreateTexture(nil, "OVERLAY")
    chart.cross:SetColorTexture(1, 1, 1, 0.4)
    chart.cross:SetWidth(1)
    chart.cross:Hide()

    -- Follows the mouse over a row, or stops with nil.
    function chart:Point(row)
        self.pointed, self.column = row, nil
        self.cross:Hide()
        GameTooltip_Hide()
        if row then self:Move() end
    end

    function chart:Move()
        local row, log = self.pointed, self.log
        if not log or row.item.title then return end
        local x = GetCursorPosition() / row:GetEffectiveScale() - (row:GetLeft() or 0) - LEFT
        local isInside = x >= 0 and x < self.width
        local column = isInside and math.floor(x / self.width * log.l / log.s) + 1 or 0
        if column == self.column then return end
        self.column = column
        self.cross:SetShown(isInside)
        if isInside then
            local left = math.min(self.width, (column - 0.5) * log.s * self.width / log.l)
            self.cross:ClearAllPoints()
            self.cross:SetPoint("TOPLEFT", LEFT + left, 0)
            self.cross:SetPoint("BOTTOMLEFT", LEFT + left, 0)
        end
        GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
        local item = row.item
        if item.aura then
            local aura = item.aura
            GameTooltip:SetText(aura.s)
            GameTooltip:AddLine(("On %s, %s"):format(item.unit, item.info), 1, 1, 1, true)
            GameTooltip:AddLine(("Up %d%% of the time, gained %s"):format(aura.p, ns.Count(aura.c, "time")), 1, 1, 1)
            if isInside then GameTooltip:AddLine("Pointing at " .. Clock((column - 1) * log.s), 0.6, 0.6, 0.6) end
        elseif isInside then
            ShowMoment(log, column, self.isPower)
        else
            GameTooltip:SetText(item.name)
            GameTooltip:AddLine(item.info, 1, 1, 1, true)
        end
        GameTooltip:Show()
    end

    function chart:ShowAxis()
        for _, label in ipairs(self.axis) do label:Hide() end
        if not self.log then return end
        local perSecond, step = self.width / self.log.l, STEPS[#STEPS]
        for index = #STEPS, 1, -1 do
            if STEPS[index] * perSecond >= 40 then step = STEPS[index] end
        end
        for index = 0, math.floor(self.log.l / step) do
            local label = self.axis[index + 1]
            if not label then
                label = UI.Label(self, "", "GameFontDisableSmall")
                self.axis[index + 1] = label
            end
            label:SetPoint("TOPLEFT", LEFT + index * step * perSecond, -4)
            label:SetText(Clock(index * step))
            label:Show()
        end
    end

    -- view: "timeline", "power", "enemies" or "players"
    function chart:ShowFight(fight, view)
        local isUptime = view == "enemies" or view == "players"
        self:Point(nil)
        self.log, self.width, self.isPower = fight.log, isUptime and NARROW or WIDE, view == "power"
        self:ShowAxis()
        if not self.log then
            return self.list:SetItems({}, fight.isWhole and "Select one of the boss fights on the left."
                or not fight.e and "Data from the combat log covers only boss fights."
                or "Nothing from the combat log was added to this fight yet.\n\nOpen the log in the log viewer, "
                .. "press Copy for addon there, and paste it here with Add log data.")
        end
        self.list:SetItems(isUptime and UptimeItems(self.log, view == "enemies")
            or TimelineItems(self.log, self.isPower), "The log had no buffs or debuffs here.")
    end
    return chart
end
