-- Form for creating or editing a raid.
local _, ns = ...

local UI, Raids = ns.UI, ns.Raids

local SIZE_PRESETS = {
    { size = 10, T = 2, H = 3, D = 5 },
    { size = 20, T = 2, H = 5, D = 13 },
    { size = 40, T = 4, H = 10, D = 26 },
}
local DEFAULT_PRESET = SIZE_PRESETS[2]
local DEFAULT_HOUR = 20

-- Moves a time by whole days or minutes. Moving by days keeps the local hour the same
-- across a daylight saving change.
local function Shift(timestamp, days, minutes)
    local moved = timestamp + days * ns.DAY + minutes * 60
    if days ~= 0 then
        local difference = date("*t", timestamp).hour - date("*t", moved).hour
        if difference > 12 then difference = difference - 24 end
        if difference < -12 then difference = difference + 24 end
        moved = moved + difference * 3600
    end
    return moved
end

local function DefaultStart()
    local tomorrow = date("*t", ns.Now() + ns.DAY)
    return time({ year = tomorrow.year, month = tomorrow.month, day = tomorrow.day, hour = DEFAULT_HOUR })
end

local function CreateItemRow(form)
    return function(row)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(18, 18)
        row.icon:SetPoint("LEFT", 4, 0)
        row.remove = UI.Button(row, "Remove", 70, function()
            table.remove(form.items, row.item.index)
            form:RefreshItems()
        end)
        row.remove:SetPoint("RIGHT", -2, 0)
        row.text = UI.Label(row, "", "GameFontHighlightSmall")
        row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        row.text:SetPoint("RIGHT", row.remove, "LEFT", -6, 0)
        row.text:SetWordWrap(false)
        row:SetScript("OnEnter", function() UI.ShowItemTooltip(row, row.item.item) end)
        row:SetScript("OnLeave", GameTooltip_Hide)
    end
end

-- onDone(raidID) is called after saving, or with nil if the form was cancelled.
function ns.CreateRaidForm(parent, onDone)
    local form = CreateFrame("Frame", nil, parent)
    form.items = {}

    form.heading = UI.Label(form, "", "GameFontNormalLarge")
    form.heading:SetPoint("TOPLEFT", 10, -10)

    local titleLabel = UI.Label(form, "Raid")
    titleLabel:SetPoint("TOPLEFT", 10, -46)
    form.title = UI.EditBox(form, 380, "For example: Molten Core", 60)
    form.title:SetPoint("TOPLEFT", 90, -40)

    -- Spots per role
    local spotsLabel = UI.Label(form, "Spots")
    spotsLabel:SetPoint("TOPLEFT", 10, -76)
    form.counts = {}
    local x = 90
    for _, role in ipairs(Raids.ROLES) do
        local label = UI.Label(form, role.name, "GameFontHighlightSmall")
        label:SetPoint("TOPLEFT", x, -76)
        local box = UI.NumberBox(form, 30, 2)
        box:SetPoint("TOPLEFT", x + 50, -70)
        form.counts[role.key] = box
        x = x + 92
    end
    local function ApplyPreset(preset)
        for _, role in ipairs(Raids.ROLES) do
            form.counts[role.key]:SetText(tostring(preset[role.key]))
        end
    end
    for index, preset in ipairs(SIZE_PRESETS) do
        local button = UI.Button(form, tostring(preset.size), 34, function() ApplyPreset(preset) end)
        button:SetPoint("TOPLEFT", x + 4 + (index - 1) * 36, -69)
    end

    -- Date and time
    local whenLabel = UI.Label(form, "Starts")
    whenLabel:SetPoint("TOPLEFT", 10, -106)
    form.when = UI.Label(form, "", "GameFontHighlight")
    form.when:SetPoint("TOPLEFT", 90, -105)
    local steps = {
        { "-1 week", -7, 0 }, { "-1 day", -1, 0 }, { "+1 day", 1, 0 }, { "+1 week", 7, 0 },
        { "-1 h", 0, -60 }, { "-15 m", 0, -15 }, { "+15 m", 0, 15 }, { "+1 h", 0, 60 },
    }
    x = 88
    for _, step in ipairs(steps) do
        local width = step[2] ~= 0 and 54 or 42
        local button = UI.Button(form, step[1], width, function()
            form.start = Shift(form.start, step[2], step[3])
            form:RefreshTime()
        end)
        button:SetNormalFontObject("GameFontNormalSmall")
        button:SetHighlightFontObject("GameFontHighlightSmall")
        button:SetPoint("TOPLEFT", x, -124)
        x = x + width + 2
    end

    local notesLabel = UI.Label(form, "Notes")
    notesLabel:SetPoint("TOPLEFT", 10, -162)
    form.notes = UI.EditBox(form, 380, "Meeting point, loot rules, voice chat...", 250)
    form.notes:SetPoint("TOPLEFT", 90, -156)

    -- Required items
    local itemsLabel = UI.Label(form, "Required items per player")
    itemsLabel:SetPoint("TOPLEFT", 10, -192)
    form.itemBox = UI.ItemBox(form, 280)
    form.itemBox:SetPoint("TOPLEFT", 16, -208)
    form.quantity = UI.NumberBox(form, 40, 4)
    form.quantity:SetPoint("LEFT", form.itemBox, "RIGHT", 14, 0)
    local add = UI.Button(form, "Add", 60, function() form:AddItem() end)
    add:SetPoint("LEFT", form.quantity, "RIGHT", 8, 0)

    form.itemList = UI.List(form, 24, CreateItemRow(form), function(row, entry)
        row.icon:SetTexture(UI.ItemIcon(entry.item))
        row.text:SetText(("%s x%d"):format(UI.ItemName(entry.item), entry.item.q))
    end)
    form.itemList:SetPoint("TOPLEFT", 10, -236)
    form.itemList:SetPoint("BOTTOMRIGHT", -10, 40)

    form.save = UI.Button(form, "Save raid", 100, function() form:Save() end)
    form.save:SetPoint("BOTTOMRIGHT", -10, 10)
    local cancel = UI.Button(form, "Back", 80, function() onDone(nil) end)
    cancel:SetPoint("RIGHT", form.save, "LEFT", -6, 0)
    form.error = UI.Label(form, "", "GameFontRedSmall")
    form.error:SetPoint("BOTTOMLEFT", 10, 14)
    form.error:SetPoint("BOTTOMRIGHT", -204, 14)

    function form:RefreshTime()
        self.when:SetText(ns.FormatTime(self.start) .. "  |cff888888(your local time)|r")
    end

    function form:RefreshItems()
        local entries = {}
        for index, item in ipairs(self.items) do
            entries[index] = { index = index, item = item }
        end
        self.itemList:SetItems(entries, "Nothing required yet. Add flasks, potions, resist gear and so on.")
    end

    function form:AddItem()
        local itemID, name = self.itemBox:GetItem()
        if not name then
            self.error:SetText("Choose an item first.")
            return false
        end
        if #self.items >= Raids.MAX_ITEMS then
            self.error:SetText(("A raid can require up to %d items."):format(Raids.MAX_ITEMS))
            return false
        end
        self.error:SetText("")
        table.insert(self.items, { i = itemID, n = name, q = math.max(1, self.quantity:GetNumber()) })
        self.itemBox:SetItem(nil, "")
        self.quantity:SetText("1")
        self:RefreshItems()
        return true
    end

    function form:Open(raid)
        self.raidID = raid and raid.id
        self.heading:SetText(raid and "Edit raid" or "New raid")
        self.title:SetText(raid and raid.d.t or "")
        self.notes:SetText(raid and raid.d.n or "")
        self.start = raid and raid.d.s or DefaultStart()
        ApplyPreset(raid and raid.d or DEFAULT_PRESET)
        self.items = {}
        for _, item in ipairs(raid and raid.d.c or {}) do
            table.insert(self.items, { i = item.i, n = item.n, q = item.q })
        end
        self.itemBox:SetItem(nil, "")
        self.quantity:SetText("1")
        self.error:SetText("")
        self:RefreshTime()
        self:RefreshItems()
        self:Show()
    end

    function form:Save()
        local title = ns.CleanText(self.title:GetText(), 60)
        if title == "" then
            self.error:SetText("Give the raid a name.")
            return
        elseif self.start <= ns.Now() then
            self.error:SetText("The start time is in the past.")
            return
        elseif self.start > ns.Now() + Raids.MAX_DAYS_AHEAD * ns.DAY then
            self.error:SetText(("Raids can be planned up to %d days ahead."):format(Raids.MAX_DAYS_AHEAD))
            return
        end
        -- Don't lose an item that was typed in but not added yet.
        local _, pendingItem = self.itemBox:GetItem()
        if pendingItem and not self:AddItem() then return end

        local data = { t = title, s = self.start, n = self.notes:GetText(), c = self.items }
        for _, role in ipairs(Raids.ROLES) do
            data[role.key] = self.counts[role.key]:GetNumber()
        end
        local raid = Raids.Save(self.raidID, data)
        if raid then
            onDone(raid.id)
        else
            self.error:SetText("The raid could not be saved.")
        end
    end

    form:Hide()
    return form
end
