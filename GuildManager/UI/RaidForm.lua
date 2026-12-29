-- Form for creating or editing a raid.
local _, ns = ...

local UI, Raids, Profiles, Dates = ns.UI, ns.Raids, ns.Profiles, ns.Dates

local OTHER = "other" -- a raid without a profile
local DEFAULT_HOUR = 20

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

-- onDone(raidID) is called after saving, or with nil if the form was cancelled.
function ns.CreateRaidForm(parent, onDone)
    local form = CreateFrame("Frame", nil, parent)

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
    form.date = UI.EditBox(form, 100, "30 Dec", 30)
    form.date:SetPoint("TOPLEFT", 90, -100)
    form.time = UI.EditBox(form, 60, "20:00", 10)
    form.time:SetPoint("LEFT", form.date, "RIGHT", 14, 0)
    for box, other in pairs({ [form.date] = form.time, [form.time] = form.date }) do
        box:HookScript("OnTextChanged", function() form:RefreshTime() end)
        box:SetScript("OnTabPressed", function() other:SetFocus() end)
    end
    form.picker = ns.CreateDatePicker(form, function(noon) form.date:SetText(Dates.Text(noon)) end)
    local pick = UI.Button(form, "Pick a day", 90, function()
        if form.picker:IsShown() then
            form.picker:Hide()
        else
            form.picker:Open(Dates.Parse(form.date:GetText()))
        end
    end)
    pick:SetPoint("LEFT", form.time, "RIGHT", 10, 0)
    form.picker:SetPoint("TOPLEFT", pick, "BOTTOMLEFT", -60, -2)
    form.when = UI.Label(form, "", "GameFontHighlightSmall")
    form.when:SetPoint("TOPLEFT", 90, -130)

    local notesLabel = UI.Label(form, "Notes")
    notesLabel:SetPoint("TOPLEFT", 10, -162)
    form.notes = UI.EditBox(form, 380, "Meeting point, loot rules, voice chat...", 250)
    form.notes:SetPoint("TOPLEFT", 90, -156)

    -- Required items
    local itemsLabel = UI.Label(form, "Required items: an amount per player, or a total for the whole raid")
    itemsLabel:SetPoint("TOPLEFT", 10, -192)
    form.editor = ns.CreateItemEditor(form, function(text) form.error:SetText(text) end)
    form.editor:SetPoint("TOPLEFT", 10, -208)
    form.editor:SetPoint("BOTTOMRIGHT", -10, 40)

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
        for _, item in ipairs(self.editor.items) do
            if not item.isDefault then
                table.insert(kept, item)
                present[Raids.ItemKey(item)] = true
            end
        end
        for _, item in ipairs(ns.RaidProfiles.Required(profile.key)) do
            if not present[Raids.ItemKey(item)] and #kept < Raids.MAX_ITEMS then
                item.isDefault = true
                table.insert(kept, item)
            end
        end
        self.editor.items = kept
        self.editor:Refresh()
    end

    -- Reads the date and time boxes into form.start, which is nil while they aren't valid.
    function form:RefreshTime()
        local noon = Dates.Parse(self.date:GetText())
        local hour, minute = Dates.ParseTime(self.time:GetText())
        self.start = noon and hour and Dates.At(noon, hour, minute) or nil
        -- The boxes have no seconds. Keep an unchanged time exact, or everyone has to answer again.
        if self.start and self.oldStart and self.oldStart - self.oldStart % 60 == self.start then
            self.start = self.oldStart
        end
        if self.start then
            self.when:SetText(ns.FormatRaidTime(self.start))
        else
            self.when:SetText(noon and "|cffff4040Write the time like 20:00 or 8pm.|r"
                or "|cffff4040Write the date like 30 Dec, Wed or tomorrow.|r")
        end
    end

    -- day is any time on the day to suggest for a new raid.
    function form:Open(raid, day)
        self.raidID = raid and raid.id
        self.heading:SetText(raid and "Edit raid" or "New raid")
        self.title:SetText(raid and raid.d.t or "")
        self.notes:SetText(raid and raid.d.n or "")
        local start = raid and raid.d.s or DefaultStart(day)
        self.oldStart = raid and start
        self.picker:Hide()
        self.date:SetText(Dates.Text(start))
        self.time:SetText(date("%H:%M", start))
        local items = {}
        self.editor:SetItems(items, "Nothing extra. Everyone still sees the recommended list for their class.", true)
        if raid then
            SetSpots(raid.d)
            for _, item in ipairs(raid.d.c) do
                table.insert(items, { i = item.i, n = item.n, q = item.q, f = item.f })
            end
            self.profile:SetValue(Profiles.Raid(raid.d.pf) and raid.d.pf or OTHER)
        else
            self.profile:SetValue(Profiles.RAIDS[1].key)
            self:ApplyProfile(Profiles.RAIDS[1])
        end
        self.error:SetText("")
        self:RefreshTime()
        self.editor:Refresh()
        self:Show()
    end

    function form:Save()
        if not ns.Permissions.Can(ns.me, "raid") then
            self.error:SetText("Your guild rank can't create raids.")
            return
        end
        self:RefreshTime()
        local title = ns.CleanText(self.title:GetText(), 60)
        if title == "" then
            self.error:SetText("Give the raid a name.")
            return
        elseif not self.start then
            self.error:SetText("Check the date and time.")
            return
        elseif self.start <= ns.Now() then
            self.error:SetText("The start time is in the past.")
            return
        elseif self.start > ns.Now() + Raids.MAX_DAYS_AHEAD * ns.DAY then
            self.error:SetText(("Raids can be planned up to %d days ahead."):format(Raids.MAX_DAYS_AHEAD))
            return
        end
        -- Don't lose an item that was typed in but not added yet.
        if not self.editor:AddPending() then return end

        local data = { t = title, s = self.start, n = self.notes:GetText(), c = self.editor.items }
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
