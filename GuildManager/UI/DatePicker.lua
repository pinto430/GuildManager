-- A month calendar for picking a raid's date. Days with raids have a star, and those when raids
-- reset a blue line.
local _, ns = ...

local UI, Raids, Dates = ns.UI, ns.Raids, ns.Dates

local CELL_WIDTH, CELL_HEIGHT, COLUMNS, ROWS = 34, 24, 7, 6

-- onPick(noon) is called with the chosen day.
function ns.CreateDatePicker(parent, onPick)
    local picker = CreateFrame("Frame", nil, parent, "TooltipBackdropTemplate")
    picker:SetSize(COLUMNS * CELL_WIDTH + 20, ROWS * CELL_HEIGHT + 66)
    picker:SetFrameStrata("DIALOG")
    picker:EnableMouse(true)
    local background = picker:CreateTexture(nil, "BACKGROUND")
    background:SetPoint("TOPLEFT", 4, -4)
    background:SetPoint("BOTTOMRIGHT", -4, 4)
    background:SetColorTexture(0.05, 0.05, 0.05, 1)

    picker.heading = UI.Label(picker, "", "GameFontNormal")
    picker.heading:SetPoint("TOP", 0, -14)
    local function Move(months)
        return function()
            picker.month = Dates.MonthStart(picker.month, months)
            picker:Refresh()
        end
    end
    picker.previous = UI.Button(picker, "<", 26, Move(-1))
    picker.previous:SetPoint("TOPLEFT", 10, -8)
    picker.following = UI.Button(picker, ">", 26, Move(1))
    picker.following:SetPoint("TOPRIGHT", -10, -8)

    picker.weekdays, picker.cells = {}, {}
    for column = 1, COLUMNS do
        local name = UI.Label(picker, "", "GameFontDisableSmall")
        name:SetPoint("TOPLEFT", 10 + (column - 1) * CELL_WIDTH, -38)
        name:SetWidth(CELL_WIDTH)
        name:SetJustifyH("CENTER")
        picker.weekdays[column] = name
    end
    for index = 1, ROWS * COLUMNS do
        local cell = CreateFrame("Button", nil, picker)
        cell:SetSize(CELL_WIDTH, CELL_HEIGHT)
        cell:SetPoint("TOPLEFT", 10 + (index - 1) % COLUMNS * CELL_WIDTH,
            -54 - math.floor((index - 1) / COLUMNS) * CELL_HEIGHT)
        cell:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        cell.selected = cell:CreateTexture(nil, "BACKGROUND", nil, 1)
        cell.selected:SetAllPoints()
        cell.selected:SetColorTexture(1, 0.82, 0, 0.35)
        cell.reset = cell:CreateTexture(nil, "ARTWORK")
        cell.reset:SetPoint("BOTTOMLEFT", 5, 2)
        cell.reset:SetPoint("BOTTOMRIGHT", -5, 2)
        cell.reset:SetHeight(2)
        cell.reset:SetColorTexture(0.2, 0.6, 1, 0.9)
        cell.text = UI.Label(cell, "", "GameFontHighlightSmall")
        cell.text:SetPoint("CENTER")
        cell:SetMotionScriptsWhileDisabled(true)
        cell:SetScript("OnClick", function()
            picker:Hide()
            onPick(cell.day)
        end)
        cell:SetScript("OnEnter", function()
            local reset = ns.Lockouts.ResetOn(cell.day)
            if not cell.raids[1] and not reset then return end
            GameTooltip:SetOwner(cell, "ANCHOR_RIGHT")
            GameTooltip:SetText(cell.raids[1] and "Already planned" or "Raids reset")
            if reset then GameTooltip:AddLine("Raids reset at " .. date("%H:%M", reset), 0.4, 0.75, 1) end
            for _, raid in ipairs(cell.raids) do
                GameTooltip:AddLine(("%s  %s"):format(date("%H:%M", raid.d.s), raid.d.t), 1, 1, 1)
            end
            GameTooltip:Show()
        end)
        cell:SetScript("OnLeave", GameTooltip_Hide)
        picker.cells[index] = cell
    end

    function picker:Refresh()
        local month = date("*t", self.month)
        self.heading:SetText(date("%B %Y", self.month))
        local offset = (month.wday - (CALENDAR_FIRST_WEEKDAY or 1)) % COLUMNS
        local raids = Raids.List()
        local today = Dates.NoonOf(ns.Now())
        local latest = Dates.AddDays(today, Raids.MAX_DAYS_AHEAD - 1)
        for index, cell in ipairs(self.cells) do
            cell.day = Dates.AddDays(self.month, index - 1 - offset)
            if index <= COLUMNS then self.weekdays[index]:SetText(date("%a", cell.day)) end
            cell.raids = {}
            for _, raid in ipairs(raids) do
                if Dates.IsSameDay(raid.d.s, cell.day) then table.insert(cell.raids, raid) end
            end
            local day = date("*t", cell.day)
            local canPick = cell.day >= today and cell.day <= latest
            cell:SetShown(day.month == month.month)
            cell:SetEnabled(canPick)
            cell.reset:SetShown(ns.Lockouts.ResetOn(cell.day) ~= nil)
            cell.selected:SetShown(self.chosen ~= nil and Dates.IsSameDay(cell.day, self.chosen))
            cell.text:SetText((not canPick and "|cff666666%d|r" or cell.raids[1] and "|cffffd100%d*|r"
                or Dates.IsSameDay(cell.day, today) and "|cff40ff40%d|r" or "%d"):format(day.day))
        end
        self.previous:SetEnabled(self.month > today)
        self.following:SetEnabled(Dates.MonthStart(self.month, 1) <= latest)
    end

    -- chosen: noon of the day to start at, or nil for today.
    function picker:Open(chosen)
        self.chosen = chosen
        self.month = Dates.MonthStart(chosen or ns.Now(), 0)
        self:Refresh()
        self:Show()
    end
    picker:Hide()
    return picker
end
