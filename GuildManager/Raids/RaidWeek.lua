-- Calendar view of the Raids tab: one week, with a column per day.
local _, ns = ...

local UI, Raids, Permissions = ns.UI, ns.Raids, ns.Permissions

local DAYS = 7
local COLUMN_WIDTH, GAP = 108, 3
local CARD_HEIGHT = 67
local MAX_CARDS = 5
local RESET_HEIGHT = 20

local function CreateCard(column, index, onOpen)
    local card = CreateFrame("Button", nil, column)
    card:SetSize(COLUMN_WIDTH - 6, CARD_HEIGHT)
    card:SetPoint("TOP", 0, -28 - (index - 1) * (CARD_HEIGHT + 3))
    local background = card:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints()
    background:SetColorTexture(1, 0.82, 0, 0.12)
    card:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

    card.time = UI.Label(card, "", "GameFontHighlightSmall")
    card.time:SetPoint("TOPLEFT", 5, -5)
    card.mine = UI.Label(card, "", "GameFontHighlightSmall")
    card.mine:SetPoint("TOPRIGHT", -5, -5)
    card.server = UI.Label(card, "", "GameFontDisableSmall")
    card.server:SetPoint("TOPLEFT", 5, -18)
    card.title = UI.Label(card, "", "GameFontNormalSmall")
    card.title:SetPoint("TOPLEFT", 5, -34)
    card.title:SetPoint("TOPRIGHT", -5, -34)
    card.title:SetWordWrap(false)
    card.count = UI.Label(card, "", "GameFontDisableSmall")
    card.count:SetPoint("TOPLEFT", 5, -49)

    card:SetScript("OnClick", function() onOpen(card.raid.id) end)
    card:SetScript("OnEnter", function()
        local raid = card.raid
        GameTooltip:SetOwner(card, "ANCHOR_RIGHT")
        GameTooltip:SetText(raid.d.t)
        GameTooltip:AddLine(ns.FormatRaidTime(raid.d.s), 1, 1, 1)
        GameTooltip:AddLine("Led by " .. raid.a, 1, 1, 1)
        GameTooltip:AddLine(Raids.OpenText(raid), 1, 1, 1, true)
        local problem = ns.Lockouts.Problem(ns.me, raid)
        if problem then GameTooltip:AddLine(problem, 1, 0.5, 0.25, true) end
        GameTooltip:Show()
    end)
    card:SetScript("OnLeave", GameTooltip_Hide)
    return card
end

local function UpdateCard(card, raid)
    card.raid = raid
    card.time:SetText(date("%H:%M", raid.d.s))
    local server = ns.FormatServerTime(raid.d.s)
    card.server:SetText(server and server .. " server" or "")
    card.mine:SetText(Raids.MyPlaceText(raid))
    card.title:SetText(raid.d.t)
    local filled, wanted, standby = 0, 0, 0
    for _, slot in pairs(Raids.Slots(raid)) do
        filled, wanted, standby = filled + slot.filled, wanted + slot.wanted, standby + slot.standby
    end
    card.count:SetText(standby > 0 and ("%d/%d, +%d standby"):format(filled, wanted, standby)
        or ("%d/%d"):format(filled, wanted))
end

-- A blue line at the time raids reset, between the raids before and after it.
local function CreateReset(column)
    local reset = CreateFrame("Frame", nil, column)
    reset:SetSize(COLUMN_WIDTH - 6, RESET_HEIGHT - 3)
    local background = reset:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints()
    background:SetColorTexture(0.2, 0.6, 1, 0.35)
    reset.text = UI.Label(reset, "", "GameFontHighlightSmall")
    reset.text:SetPoint("CENTER")
    reset:EnableMouse(true)
    reset:SetScript("OnEnter", function()
        GameTooltip:SetOwner(reset, "ANCHOR_RIGHT")
        GameTooltip:SetText("Raids reset")
        GameTooltip:AddLine(ns.FormatRaidTime(reset.time), 1, 1, 1)
        GameTooltip:AddLine("Every raid can be done again after this, once per character.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    reset:SetScript("OnLeave", GameTooltip_Hide)
    return reset
end

-- onOpen(raidID) opens a raid. onCreate(day) plans one on that day.
function ns.CreateRaidWeek(parent, onOpen, onCreate)
    local week = CreateFrame("Frame", nil, parent)

    week.heading = UI.Label(week, "", "GameFontNormalLarge")
    week.heading:SetPoint("TOP", 0, -10)
    local function Move(days)
        return function()
            week.anchor = (week.anchor or ns.Now()) + days * ns.DAY
            week:Refresh()
        end
    end
    local previous = UI.Button(week, "< Previous", 90, Move(-DAYS))
    previous:SetPoint("TOPLEFT", 8, -6)
    local today = UI.Button(week, "This week", 90, function()
        week.anchor = nil -- follows the current date
        week:Refresh()
    end)
    today:SetPoint("LEFT", previous, "RIGHT", 4, 0)
    local following = UI.Button(week, "Next >", 90, Move(DAYS))
    following:SetPoint("TOPRIGHT", -8, -6)

    week.columns = {}
    for index = 1, DAYS do
        local column = CreateFrame("Frame", nil, week)
        column:SetWidth(COLUMN_WIDTH)
        column:SetPoint("TOPLEFT", 8 + (index - 1) * (COLUMN_WIDTH + GAP), -36)
        column:SetPoint("BOTTOMLEFT", 8 + (index - 1) * (COLUMN_WIDTH + GAP), 8)
        column.background = column:CreateTexture(nil, "BACKGROUND")
        column.background:SetAllPoints()
        column.name = UI.Label(column, "", "GameFontNormalSmall")
        column.name:SetPoint("TOP", 0, -8)
        column.more = UI.Label(column, "", "GameFontDisableSmall")
        column.more:SetPoint("BOTTOM", 0, 34)
        column.add = UI.Button(column, "+ Raid", 80, function() onCreate(column.day) end)
        column.add:SetPoint("BOTTOM", 0, 6)
        column.cards = {}
        column.reset = CreateReset(column)
        week.columns[index] = column
    end

    function week:Refresh()
        local canCreate = Permissions.Can(ns.me, "raid")
        local days = Raids.Week(self.anchor or ns.Now())
        self.heading:SetText(("%s - %s"):format(date("%b %d", days[1].time), date("%b %d, %Y", days[DAYS].time)))
        for index, day in ipairs(days) do
            local column = self.columns[index]
            column.day = day.time
            column.name:SetText((day.isToday and "|cff40ff40%s|r" or "%s"):format(date("%a %d", day.time)))
            column.background:SetColorTexture(1, 1, 1, day.isToday and 0.10 or 0.04)
            column.add:SetShown(canCreate and day.canPlan)
            for number = 1, math.max(#column.cards, math.min(#day.raids, MAX_CARDS)) do
                local raid = number <= MAX_CARDS and day.raids[number]
                if raid and not column.cards[number] then
                    column.cards[number] = CreateCard(column, number, onOpen)
                end
                column.cards[number]:SetShown(raid and true or false)
                if raid then UpdateCard(column.cards[number], raid) end
            end
            local reset, before = ns.Lockouts.ResetOn(day.time), 0
            for number = 1, math.min(#day.raids, MAX_CARDS) do
                local isAfter = reset ~= nil and day.raids[number].d.s >= reset
                if not isAfter then before = number end
                column.cards[number]:SetPoint("TOP", 0,
                    -28 - (number - 1) * (CARD_HEIGHT + 3) - (isAfter and RESET_HEIGHT or 0))
            end
            column.reset:SetShown(reset ~= nil)
            if reset then
                column.reset.time = reset
                column.reset.text:SetText("|A:common-icon-undo:12:12|a Reset " .. date("%H:%M", reset))
                column.reset:SetPoint("TOP", 0, -28 - before * (CARD_HEIGHT + 3))
            end
            local hidden = #day.raids - MAX_CARDS
            column.more:SetText(hidden > 0 and ("+%d more in the list"):format(hidden) or "")
        end
    end
    return week
end
