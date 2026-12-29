-- History view of the Raids tab: past raids, with their loot, members and bosses.
local _, ns = ...

local UI, History = ns.UI, ns.History

local LIST_WIDTH = 270
local LOOT, MEMBERS, BOSSES = 1, 2, 3

local function CreateRecordRow(pane)
    return function(row)
        UI.MakeSelectable(row)
        row.title = UI.Label(row, "", "GameFontNormal")
        row.title:SetPoint("TOPLEFT", 8, -5)
        row.title:SetPoint("TOPRIGHT", -8, -5)
        row.title:SetWordWrap(false)
        row.time = UI.Label(row, "", "GameFontHighlightSmall")
        row.time:SetPoint("TOPLEFT", 8, -21)
        row.summary = UI.Label(row, "", "GameFontDisableSmall")
        row.summary:SetPoint("TOPLEFT", 8, -35)
        row:SetScript("OnClick", function()
            pane.selectedID = row.item.id
            pane:Refresh()
        end)
    end
end

local function UpdateRecordRow(pane)
    return function(row, record)
        row.selected:SetShown(record.id == pane.selectedID)
        row.title:SetText(record.d.t)
        row.time:SetText(ns.FormatDate(record.d.s))
        row.summary:SetText(History.Summary(record) .. (History.Link(record) and ", log" or ""))
    end
end

local function CreateLootRow(pane)
    return function(row)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(24, 24)
        row.icon:SetPoint("LEFT", 6, 0)
        row.remove = UI.Button(row, "Remove", 70, function()
            History.RemoveLoot(pane.record.id, row.item.index)
        end)
        row.remove:SetPoint("RIGHT", -4, 0)
        row.name = UI.Label(row, "", "GameFontHighlight")
        row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, 1)
        row.name:SetPoint("TOPRIGHT", -82, -5)
        row.name:SetWordWrap(false)
        row.winner = UI.Label(row, "", "GameFontHighlightSmall")
        row.winner:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 8, -2)
        row:SetScript("OnEnter", function() UI.ShowItemTooltip(row, row.item) end)
        row:SetScript("OnLeave", GameTooltip_Hide)
    end
end

local function UpdateLootRow(pane)
    return function(row, item)
        row.icon:SetTexture(UI.ItemIcon(item))
        row.name:SetText(UI.ItemName(item) .. (item.q > 1 and " x" .. item.q or ""))
        local winner = item.w and UI.PlayerName(item.w, pane.classes[item.w]) or "|cff888888Nobody listed|r"
        row.winner:SetText(winner .. (item.b and "  |cff888888from " .. item.b .. "|r" or ""))
        row.remove:SetShown(pane.canEdit)
    end
end

local function CreateTextRow(row)
    row.left = UI.Label(row, "", "GameFontHighlight")
    row.left:SetPoint("LEFT", 8, 0)
    row.left:SetWidth(280)
    row.left:SetWordWrap(false)
    row.right = UI.Label(row, "", "GameFontHighlightSmall")
    row.right:SetPoint("LEFT", row.left, "RIGHT", 8, 0)
end

local function UpdateTextRow(row, item)
    row.left:SetText(item.left)
    row.right:SetText(item.right)
end

local function AskForLink(record)
    local hasOwn = select(2, History.Link(record)) == ns.me
    UI.AskText("Paste the Warcraft Logs link of this raid" .. (hasOwn and ', or type "none" to remove yours.' or "."),
        200, function(text)
            if hasOwn and strtrim(text):lower() == "none" then
                History.SetLink(record, nil)
                return
            end
            local link = History.CleanLink(text)
            if not link then
                ns.Print("That isn't a Warcraft Logs report. The link looks like "
                    .. "https://www.warcraftlogs.com/reports/...")
            elseif not History.SetLink(record, link) then
                ns.Print("The link couldn't be added.")
            end
        end)
end

local function CreateLootBar(detail, pane)
    local bar = CreateFrame("Frame", nil, detail)
    bar:SetHeight(28)
    bar.item = UI.ItemBox(bar, 200)
    bar.item:SetPoint("LEFT", 10, 0)
    bar.winner = UI.EditBox(bar, 160, "Who got it (optional)", 80)
    bar.winner:SetPoint("LEFT", bar.item, "RIGHT", 14, 0)
    local add = UI.Button(bar, "Add loot", 80, function()
        local itemID, name = bar.item:GetItem()
        if not name then return end
        if History.AddLoot(pane.record.id, { i = itemID, n = name }, bar.winner:GetText()) then
            bar.item:SetItem(nil, "")
            bar.winner:SetText("")
            bar.item:ClearFocus()
            bar.winner:ClearFocus()
        end
    end)
    add:SetPoint("LEFT", bar.winner, "RIGHT", 8, 0)
    return bar
end

local function CreateDetail(parent, pane)
    local detail = CreateFrame("Frame", nil, parent)
    detail.title = UI.Label(detail, "", "GameFontNormalLarge")
    detail.title:SetPoint("TOPLEFT", 10, -10)
    detail.title:SetPoint("TOPRIGHT", -120, -10)
    detail.title:SetWordWrap(false)
    detail.time = UI.Label(detail, "", "GameFontHighlight")
    detail.time:SetPoint("TOPLEFT", 10, -32)
    detail.author = UI.Label(detail, "", "GameFontDisableSmall")
    detail.author:SetPoint("TOPLEFT", 10, -52)
    detail.remove = UI.Button(detail, "Delete record", 104, function()
        local record = pane.record
        UI.Confirm(("Delete the record of %s for everyone?"):format(record.d.t), "Delete", function()
            History.Remove(record)
        end)
    end)
    detail.remove:SetPoint("TOPRIGHT", -8, -8)
    detail.export = UI.Button(detail, "Export", 104, function()
        UI.ShowCopy("Export: " .. pane.record.d.t, History.Export(pane.record))
    end)
    detail.export:SetPoint("TOPRIGHT", -8, -34)
    detail.addLink = UI.Button(detail, "", 116, function() AskForLink(pane.record) end)
    detail.addLink:SetPoint("TOPRIGHT", -8, -74)
    detail.copyLink = UI.Button(detail, "Copy log link", 104, function()
        local link, author = History.Link(pane.record)
        UI.ShowCopy("Combat log, added by " .. author, link)
    end)

    local body = CreateFrame("Frame", nil, detail, "InsetFrameTemplate")
    body:SetPoint("TOPLEFT", 6, -100)
    body:SetPoint("BOTTOMRIGHT", -6, 40)
    local holder = CreateFrame("Frame", nil, detail)
    holder:SetSize(300, 24)
    holder:SetPoint("BOTTOMLEFT", body, "TOPLEFT", 6, 0)
    detail.view = LOOT
    local tabs = UI.Tabs(holder, { "Loot", "Members", "Bosses" }, "PanelTopTabButtonTemplate", function(index)
        detail.view = index
        detail:ShowView()
    end)
    tabs[1]:SetPoint("BOTTOMLEFT")

    detail.lists = {
        [LOOT] = UI.List(body, 36, CreateLootRow(pane), UpdateLootRow(pane)),
        [MEMBERS] = UI.List(body, 20, CreateTextRow, UpdateTextRow),
        [BOSSES] = UI.List(body, 24, CreateTextRow, UpdateTextRow),
    }
    for _, list in ipairs(detail.lists) do
        list:SetPoint("TOPLEFT", 4, -4)
        list:SetPoint("BOTTOMRIGHT", -4, 4)
    end
    detail.bar = CreateLootBar(detail, pane)
    detail.bar:SetPoint("BOTTOMLEFT", 6, 6)
    detail.bar:SetPoint("BOTTOMRIGHT", -6, 6)

    function detail:ShowView()
        for index, list in ipairs(self.lists) do list:SetShown(index == self.view) end
        self.bar:SetShown(self.view == LOOT and pane.canEdit)
    end

    function detail:Refresh(record)
        local data = record.d
        self.title:SetText(data.t)
        self.time:SetText(("%s to %s"):format(ns.FormatDate(data.s), date("%H:%M", data.f)))
        self.author:SetText(("%s. Recorded by %s."):format(History.Summary(record), record.a))
        self.remove:SetShown(History.IsMine(record))
        local hasLink, canLink = History.Link(record) ~= nil, History.CanLink(record)
        self.addLink:SetShown(canLink)
        self.addLink:SetText(hasLink and "Change log link" or "Add log link")
        self.copyLink:SetShown(hasLink)
        self.copyLink:SetPoint("TOPRIGHT", canLink and -128 or -8, -74)

        local loot, members, bosses = {}, {}, {}
        for index, item in ipairs(data.l) do
            table.insert(loot, { index = index, i = item.i, n = item.n, q = item.q, w = item.w, b = item.b })
        end
        for _, member in ipairs(data.m) do
            table.insert(members, {
                left = UI.PlayerName(member.n, member.c),
                right = member.k >= #data.b and "All bosses" or ("%d of %d bosses"):format(member.k, #data.b),
            })
        end
        for index, boss in ipairs(data.b) do
            table.insert(bosses, { left = index .. ". " .. boss.n, right = date("%H:%M", boss.t) })
        end
        self.lists[LOOT]:SetItems(loot, "No epic loot was recorded.")
        self.lists[MEMBERS]:SetItems(members)
        self.lists[BOSSES]:SetItems(bosses)
        self:ShowView()
    end
    return detail
end

function ns.CreateHistoryPane(parent)
    local pane = CreateFrame("Frame", nil, parent)
    pane.classes = {}
    pane.list = UI.List(pane, 52, CreateRecordRow(pane), UpdateRecordRow(pane))
    pane.list:SetPoint("TOPLEFT", 4, -4)
    pane.list:SetPoint("BOTTOMLEFT", 4, 8)
    pane.list:SetWidth(LIST_WIDTH)
    pane.detail = CreateDetail(pane, pane)
    pane.detail:SetPoint("TOPLEFT", LIST_WIDTH + 8, 0)
    pane.detail:SetPoint("BOTTOMRIGHT")

    function pane:Refresh()
        local records = History.List()
        self.record = records[1]
        for _, record in ipairs(records) do
            if record.id == self.selectedID then self.record = record end
        end
        self.selectedID = self.record and self.record.id
        self.canEdit = self.record ~= nil and History.CanEdit(self.record)
        self.classes = {}
        for _, member in ipairs(self.record and self.record.d.m or {}) do self.classes[member.n] = member.c end
        self.list:SetItems(records, "No past raids yet. Guild raids are recorded when a boss dies, "
            .. "if someone whose rank can record raids is there with this addon.")
        self.detail:SetShown(self.record ~= nil)
        if self.record then self.detail:Refresh(self.record) end
    end
    return pane
end
