-- Part of the Market tab: items our quests or a recipe still need, with buttons to request them.
local _, ns = ...

local UI, Quests = ns.UI, ns.Quests

-- Why an item can't be requested, or nil if it can.
local function Blocker(item)
    if item.q == 0 then return "Have it" end
    if item.request then return "Requested " .. item.request.d.it.q end
    if item.isLoading then return "Loading" end
    return item.i and UI.IsBound(item.i) and "BoP" or nil
end

-- What "Request all" would post.
local function Requestable(project)
    local items = {}
    for _, item in ipairs(project.items) do
        if not Blocker(item) then table.insert(items, item) end
    end
    return items
end

local function RequestAll(project)
    local items, names = Requestable(project), {}
    for _, item in ipairs(items) do table.insert(names, ("%s x%d"):format(item.n, item.q)) end
    UI.Confirm(("Post these requests without a price?\n\n%s"):format(table.concat(names, "\n")), "Post", function()
        local posted = Quests.Request(project, items)
        ns.Print(("Posted %s for %s."):format(ns.Count(posted, "request"), project.title))
    end)
end

-- A row is either a quest or recipe, or one of its items.
local function CreateRow(onRequest)
    return function(row)
        row.band = row:CreateTexture(nil, "BACKGROUND")
        row.band:SetAllPoints()
        row.band:SetColorTexture(1, 1, 1, 0.08)
        row.icon = UI.RowIcon(row, 24, 8)
        row.all = UI.Button(row, "Request all", 90, function() RequestAll(row.item.project) end)
        row.all:SetPoint("RIGHT", -4, 0)
        row.request = UI.Button(row, "Request", 74, function() onRequest(row.item.project, row.item.item) end)
        row.request:SetPoint("RIGHT", -4, 0)
        row.state = UI.Label(row, "", "GameFontDisableSmall")
        row.state:SetPoint("RIGHT", -8, 0)
        row.title = UI.Line(row, "GameFontNormal")
        row.title:SetPoint("LEFT", 8, 0)
        row.title:SetPoint("RIGHT", -100, 0)
        row.name = UI.Line(row, "GameFontHighlight")
        row.name:SetPoint("TOPLEFT", 40, -5)
        row.name:SetPoint("TOPRIGHT", -84, -5)
        row.info = UI.Line(row, "GameFontDisableSmall")
        row.info:SetPoint("TOPLEFT", 40, -21)
        row.info:SetPoint("TOPRIGHT", -84, -21)
        UI.ItemTooltip(row, function() return row.item.item end)
    end
end

local function UpdateRow(row, entry)
    local item = entry.item
    row.band:SetShown(not item)
    row.icon:SetShown(item ~= nil)
    row.title:SetText(not item and entry.project.title or "")
    row.all:SetShown(not item and Requestable(entry.project)[2] ~= nil)
    if not item then
        row.name:SetText("")
        row.info:SetText("")
        row.state:SetText("")
        row.request:Hide()
        return
    end
    row.icon:SetTexture(UI.ItemIcon(item))
    row.name:SetText(item.q > 0 and ("%s x%d"):format(UI.ItemName(item), item.q) or UI.ItemName(item))
    row.info:SetText(("You have %d of %d.%s"):format(item.have, item.needed,
        item.crafters[1] and "  Made by: " .. table.concat(item.crafters, ", ") or ""))
    local blocker = Blocker(item)
    row.state:SetText(blocker or "")
    row.request:SetShown(not blocker)
end

-- onRequest(project, item) opens the request form. onBack() closes this view.
function ns.CreateQuestView(parent, onRequest, onBack)
    local view = CreateFrame("Frame", nil, parent)
    local heading = UI.Label(view, "", "GameFontNormalLarge")
    heading:SetPoint("TOPLEFT", 10, -10)
    local info = UI.Label(view, "", "GameFontHighlightSmall")
    info:SetPoint("TOPLEFT", 10, -34)
    info:SetPoint("TOPRIGHT", -10, -34)
    view.list = UI.List(view, 38, CreateRow(onRequest), UpdateRow)
    view.list:SetPoint("TOPLEFT", 6, -64)
    view.list:SetPoint("BOTTOMRIGHT", -6, 40)
    local back = UI.Button(view, "Back", 80, onBack)
    back:SetPoint("BOTTOMRIGHT", -10, 10)
    view.times = UI.NumberBox(view, 40, 3)
    view.times:SetPoint("BOTTOMLEFT", 104, 11)
    view.times:HookScript("OnTextChanged", function()
        if view:IsVisible() then view:Refresh() end
    end)
    local timesLabel = UI.Label(view.times, "Times to craft")
    timesLabel:SetPoint("RIGHT", view.times, "LEFT", -10, 0)

    -- recipe is { id, name }, or nil for the items of our quests. questID limits those to one quest.
    function view:Open(recipe, questID)
        self.recipe, self.questID = recipe, questID
        self.times:SetText("1")
        self.times:SetShown(recipe ~= nil)
        local title, text = "Items for your quests", "What quests in your log still need."
        if recipe then
            title, text = "Ingredients for a recipe", "What you still need to make this."
        elseif questID then
            title, text = "Items for a quest", "What you still need for this quest."
        end
        heading:SetText(title)
        info:SetText(text .. " Request opens the form so you can add a price.")
        self:Show()
    end

    function view:Refresh()
        local rows = {}
        local projects = self.recipe and { Quests.ForRecipe(self.recipe, math.max(1, self.times:GetNumber())) }
            or self.questID and { Quests.ForQuest(self.questID) } or Quests.List()
        for _, project in ipairs(projects) do
            table.insert(rows, { project = project })
            for _, item in ipairs(project.items) do table.insert(rows, { project = project, item = item }) end
        end
        self.list:SetItems(rows, self.questID and "This quest needs no more items."
            or "None of your quests need items right now.")
    end
    -- Quest texts can arrive late, and counts change as items are found.
    view:RegisterEvent("QUEST_LOG_UPDATE")
    view:RegisterEvent("BAG_UPDATE_DELAYED")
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
