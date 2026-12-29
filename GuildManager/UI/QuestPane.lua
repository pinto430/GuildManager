-- Part of the Market tab: items our quests still need, with buttons to request them.
local _, ns = ...

local UI, Quests = ns.UI, ns.Quests

-- What "Request all" would post: not those already requested or that can't be traded.
local function Requestable(quest)
    local items = {}
    for _, item in ipairs(quest.items) do
        if not item.isRequested and not (item.i and UI.IsBound(item.i)) then table.insert(items, item) end
    end
    return items
end

local function RequestAll(quest)
    local items, names = Requestable(quest), {}
    for _, item in ipairs(items) do table.insert(names, ("%s x%d"):format(item.n, item.q)) end
    UI.Confirm(("Post these requests without a price?\n\n%s"):format(table.concat(names, "\n")), "Post", function()
        local posted = Quests.Request(quest, items)
        ns.Print(("Posted %d request%s for %s."):format(posted, posted == 1 and "" or "s", quest.title))
    end)
end

-- A row is either a quest or one of its items.
local function CreateRow(onRequest)
    return function(row)
        row.band = row:CreateTexture(nil, "BACKGROUND")
        row.band:SetAllPoints()
        row.band:SetColorTexture(1, 1, 1, 0.08)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(24, 24)
        row.icon:SetPoint("LEFT", 8, 0)
        row.all = UI.Button(row, "Request all", 90, function() RequestAll(row.item.quest) end)
        row.all:SetPoint("RIGHT", -4, 0)
        row.request = UI.Button(row, "Request", 74, function() onRequest(row.item.quest, row.item.item) end)
        row.request:SetPoint("RIGHT", -4, 0)
        row.state = UI.Label(row, "", "GameFontDisableSmall")
        row.state:SetPoint("RIGHT", -8, 0)
        row.title = UI.Label(row, "", "GameFontNormal")
        row.title:SetPoint("LEFT", 8, 0)
        row.title:SetPoint("RIGHT", -100, 0)
        row.title:SetWordWrap(false)
        row.name = UI.Label(row, "", "GameFontHighlight")
        row.name:SetPoint("TOPLEFT", 40, -5)
        row.name:SetPoint("TOPRIGHT", -84, -5)
        row.name:SetWordWrap(false)
        row.info = UI.Label(row, "", "GameFontDisableSmall")
        row.info:SetPoint("TOPLEFT", 40, -21)
        row.info:SetPoint("TOPRIGHT", -84, -21)
        row.info:SetWordWrap(false)
        row:SetScript("OnEnter", function() UI.ShowItemTooltip(row, row.item.item) end)
        row:SetScript("OnLeave", GameTooltip_Hide)
    end
end

local function UpdateRow(row, entry)
    local item = entry.item
    row.band:SetShown(not item)
    row.icon:SetShown(item ~= nil)
    row.title:SetText(not item and entry.quest.title or "")
    row.all:SetShown(not item and Requestable(entry.quest)[2] ~= nil)
    if not item then
        row.name:SetText("")
        row.info:SetText("")
        row.state:SetText("")
        row.request:Hide()
        return
    end
    row.icon:SetTexture(UI.ItemIcon(item))
    row.name:SetText(("%s x%d"):format(UI.ItemName(item), item.q))
    row.info:SetText(("You have %d of %d.%s"):format(item.have, item.needed,
        item.crafters[1] and "  Made by: " .. table.concat(item.crafters, ", ") or ""))
    local isBound = item.i ~= nil and UI.IsBound(item.i)
    row.state:SetText(item.isRequested and "Requested" or isBound and "BoP" or "")
    row.request:SetShown(not item.isRequested and not isBound)
end

-- onRequest(quest, item) opens the request form. onBack() closes this view.
function ns.CreateQuestView(parent, onRequest, onBack)
    local view = CreateFrame("Frame", nil, parent)
    local heading = UI.Label(view, "Items for your quests", "GameFontNormalLarge")
    heading:SetPoint("TOPLEFT", 10, -10)
    local info = UI.Label(view, "What quests in your log still need. Request opens the form so you can add a price.",
        "GameFontHighlightSmall")
    info:SetPoint("TOPLEFT", 10, -34)
    info:SetPoint("TOPRIGHT", -10, -34)
    view.list = UI.List(view, 38, CreateRow(onRequest), UpdateRow)
    view.list:SetPoint("TOPLEFT", 6, -64)
    view.list:SetPoint("BOTTOMRIGHT", -6, 40)
    local back = UI.Button(view, "Back", 80, onBack)
    back:SetPoint("BOTTOMRIGHT", -10, 10)

    function view:Refresh()
        local rows = {}
        for _, quest in ipairs(Quests.List()) do
            table.insert(rows, { quest = quest })
            for _, item in ipairs(quest.items) do table.insert(rows, { quest = quest, item = item }) end
        end
        self.list:SetItems(rows, "None of your quests need items right now.")
    end
    -- Quest texts can arrive late, and change as items are found.
    view:RegisterEvent("QUEST_LOG_UPDATE")
    view:SetScript("OnEvent", function()
        if not view:IsVisible() or view.isWaiting then return end
        view.isWaiting = true
        C_Timer.After(0.5, function()
            view.isWaiting = nil
            if view:IsVisible() then view:Refresh() end
        end)
    end)
    view:Hide()
    return view
end
