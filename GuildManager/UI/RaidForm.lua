-- Form for creating or editing a raid.
local _, ns = ...

local UI, Raids, Profiles = ns.UI, ns.Raids, ns.Profiles

local OTHER = "other" -- a raid without a profile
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

-- True for an empty title or one filled in from a profile, so it's safe to replace.
local function IsDefaultTitle(title)
    if title == "" then return true end
    for _, profile in ipairs(Profiles.RAIDS) do
        if title == profile.name then return true end
    end
    return false
end

-- The usual hour on the given day, or tomorrow. If that has passed, the next full hour.
local function DefaultStart(day)
    local when = date("*t", day or ns.Now() + ns.DAY)
    local start = time({ year = when.year, month = when.month, day = when.day, hour = DEFAULT_HOUR })
    if start <= ns.Now() then
        start = ns.Now() - ns.Now() % 3600 + 3600
    end
    return start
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
    local choices = {}
    for _, profile in ipairs(Profiles.RAIDS) do
        table.insert(choices, { key = profile.key, name = ("%s (%d)"):format(profile.name, profile.size) })
    end
    table.insert(choices, { key = OTHER, name = "Other" })
    form.profile = UI.Dropdown(form, 150, choices, function(key) form:ApplyProfile(Profiles.Raid(key)) end)
    form.profile:SetPoint("TOPLEFT", 88, -38)
    form.title = UI.EditBox(form, 210, "Name shown in the list", 60)
    form.title:SetPoint("TOPLEFT", 260, -40)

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
    local function SetSpots(preset)
        for _, role in ipairs(Raids.ROLES) do
            form.counts[role.key]:SetText(tostring(preset[role.key]))
        end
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
    local itemsLabel = UI.Label(form, "Required items per player, on top of the class lists")
    itemsLabel:SetPoint("TOPLEFT", 10, -192)
    form.itemBox = UI.ItemBox(form, 200)
    form.itemBox:SetPoint("TOPLEFT", 16, -208)
    form.quantity = UI.NumberBox(form, 40, 4)
    form.quantity:SetPoint("LEFT", form.itemBox, "RIGHT", 14, 0)
    form.audience = UI.Dropdown(form, 110, Profiles.AUDIENCES)
    form.audience:SetPoint("LEFT", form.quantity, "RIGHT", 10, 0)
    local add = UI.Button(form, "Add", 60, function() form:AddItem() end)
    add:SetPoint("LEFT", form.audience, "RIGHT", 8, 0)

    form.itemList = UI.List(form, 24, CreateItemRow(form), function(row, entry)
        row.icon:SetTexture(UI.ItemIcon(entry.item))
        row.text:SetText(("%s x%d  |cff888888%s|r"):format(UI.ItemName(entry.item), entry.item.q,
            Profiles.Audience(entry.item.f or "ALL").name))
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

    -- Fills in a raid's defaults. Items the leader added stay; ones from the previous
    -- profile are replaced.
    function form:ApplyProfile(profile)
        if not profile then return end
        if IsDefaultTitle(self.title:GetText()) then self.title:SetText(profile.name) end
        SetSpots(profile)
        local kept, present = {}, {}
        for _, item in ipairs(self.items) do
            if not item.isDefault then
                table.insert(kept, item)
                if item.i and not item.f then present[item.i] = true end
            end
        end
        for _, item in ipairs(Profiles.RaidItems(profile)) do
            if not present[item.i] and #kept < Raids.MAX_ITEMS then
                item.isDefault = true
                table.insert(kept, item)
            end
        end
        self.items = kept
        self:RefreshItems()
    end

    function form:RefreshTime()
        self.when:SetText(ns.FormatTime(self.start) .. "  |cff888888(your local time)|r")
    end

    function form:RefreshItems()
        local entries = {}
        for index, item in ipairs(self.items) do
            entries[index] = { index = index, item = item }
        end
        self.itemList:SetItems(entries, "Nothing extra. Everyone still sees the recommended list for their class.")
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
        local audience = self.audience.value
        table.insert(self.items, {
            i = itemID, n = name, q = math.max(1, self.quantity:GetNumber()),
            f = audience ~= "ALL" and audience or nil,
        })
        self.itemBox:SetItem(nil, "")
        self.quantity:SetText("1")
        self:RefreshItems()
        return true
    end

    -- day is any time on the day to suggest for a new raid.
    function form:Open(raid, day)
        self.raidID = raid and raid.id
        self.heading:SetText(raid and "Edit raid" or "New raid")
        self.title:SetText(raid and raid.d.t or "")
        self.notes:SetText(raid and raid.d.n or "")
        self.start = raid and raid.d.s or DefaultStart(day)
        self.items = {}
        self.audience:SetValue("ALL")
        if raid then
            SetSpots(raid.d)
            for _, item in ipairs(raid.d.c) do
                table.insert(self.items, { i = item.i, n = item.n, q = item.q, f = item.f })
            end
            self.profile:SetValue(Profiles.Raid(raid.d.pf) and raid.d.pf or OTHER)
        else
            self.profile:SetValue(Profiles.RAIDS[1].key)
            self:ApplyProfile(Profiles.RAIDS[1])
        end
        self.itemBox:SetItem(nil, "")
        self.quantity:SetText("1")
        self.error:SetText("")
        self:RefreshTime()
        self:RefreshItems()
        self:Show()
    end

    function form:Save()
        if not ns.Permissions.CanCreateRaids(ns.me) then
            self.error:SetText("Your guild rank can't create raids.")
            return
        end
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
        if self.profile.value ~= OTHER then data.pf = self.profile.value end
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
