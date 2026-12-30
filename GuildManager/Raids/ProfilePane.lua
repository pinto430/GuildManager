-- Editor for the raid profiles: the items new raids require, and those recommended per spec.
local _, ns = ...

local UI, Profiles, RaidProfiles = ns.UI, ns.Profiles, ns.RaidProfiles

local REQUIRED, RECOMMENDED = "required", "recommended"

-- Changes when someone saves this raid's profile.
local function Stamp(raidKey)
    local record = RaidProfiles.Current(raidKey)
    return record and record.id .. record.r or ""
end

-- onDone() is called after saving or going back.
function ns.CreateProfilePane(parent, specOptions, onDone)
    local pane = CreateFrame("Frame", nil, parent)
    local heading = UI.Label(pane, "Raid profiles", "GameFontNormalLarge")
    heading:SetPoint("TOPLEFT", 10, -10)
    local info = UI.Label(pane, "Applies to the whole guild. Required items are filled in for new raids; raids "
        .. "already planned keep theirs. Recommended items change for all raids at once.", "GameFontHighlightSmall")
    info:SetPoint("TOPLEFT", 10, -34)
    info:SetPoint("TOPRIGHT", -10, -34)

    local raids = {}
    for _, raid in ipairs(Profiles.RAIDS) do table.insert(raids, { key = raid.key, name = raid.name }) end
    local function Show() pane:ShowList() end
    pane.raid = UI.Dropdown(pane, 140, raids, Show)
    pane.raid:SetPoint("TOPLEFT", 8, -68)
    pane.kind = UI.Dropdown(pane, 140, {
        { key = REQUIRED, name = "Required items" }, { key = RECOMMENDED, name = "Recommended items" },
    }, Show)
    pane.kind:SetPoint("LEFT", pane.raid, "RIGHT", 8, 0)
    pane.spec = UI.Dropdown(pane, 170, specOptions, Show)
    pane.spec:SetPoint("LEFT", pane.kind, "RIGHT", 8, 0)
    pane.status = UI.Label(pane, "", "GameFontDisableSmall")
    pane.status:SetPoint("TOPLEFT", 10, -102)

    pane.error = UI.Label(pane, "", "GameFontRedSmall")
    pane.error:SetPoint("BOTTOMLEFT", 10, 38)
    pane.editor = ns.CreateItemEditor(pane, function(text) pane.error:SetText(text) end, function()
        pane:SetList(pane.editor.items)
    end)
    pane.editor:SetPoint("TOPLEFT", 10, -122)
    pane.editor:SetPoint("BOTTOMRIGHT", -10, 56)

    local save = UI.Button(pane, "Save profiles", 110, function() pane:Save() end)
    save:SetPoint("BOTTOMRIGHT", -10, 10)
    local back = UI.Button(pane, "Back", 80, function() onDone() end)
    back:SetPoint("RIGHT", save, "LEFT", -6, 0)
    pane.reset = UI.Button(pane, "Use default list", 120, function()
        pane:SetList(nil)
        pane:ShowList()
    end)
    pane.reset:SetPoint("BOTTOMLEFT", 8, 10)

    -- The raid's draft. Each raid keeps its changes until they are saved or the pane closes.
    local function Draft()
        local key = pane.raid.value
        pane.drafts[key] = pane.drafts[key] or { data = RaidProfiles.Draft(key), stamp = Stamp(key) }
        return pane.drafts[key]
    end

    -- list: the changed list, or nil for the default one.
    function pane:SetList(list)
        local draft = Draft()
        draft.isChanged = true
        if self.kind.value == REQUIRED then
            draft.data.c = list
        else
            draft.data.s[self.spec.value] = list
        end
        self:RefreshStatus()
    end

    local function CurrentList()
        local data = Draft().data
        if pane.kind.value == REQUIRED then return data.c end
        return data.s[pane.spec.value]
    end

    function pane:RefreshStatus()
        local list, record = CurrentList(), RaidProfiles.Current(self.raid.value)
        self.reset:SetShown(list ~= nil)
        self.status:SetText((list and "Changed by your guild." or "The addon's default list.")
            .. (record and ("  Last saved by %s, %s."):format(record.a, ns.FormatTime(record.r)) or "")
            .. (Draft().isChanged and "  " .. ns.Yellow("Not saved yet.") or ""))
    end

    function pane:ShowList()
        local isRequired = self.kind.value == REQUIRED
        self.spec:SetShown(not isRequired)
        local list, items = CurrentList(), {}
        if not list then
            list = isRequired and RaidProfiles.DefaultRequired(self.raid.value)
                or RaidProfiles.DefaultRecommended(self.raid.value, self.spec.value)
        end
        for _, item in ipairs(list) do table.insert(items, item) end
        self.error:SetText("")
        self.editor:SetItems(items, "This list is empty.", isRequired)
        self:RefreshStatus()
    end

    function pane:Open()
        self.drafts = {}
        self:ShowList()
        self:Show()
    end

    function pane:Save()
        if not self.editor:AddPending() then return end
        if not ns.Permissions.Can(ns.me, "profile") then
            self.error:SetText("Your guild rank can't edit raid profiles.")
            return
        end
        for key, draft in pairs(self.drafts) do
            if draft.isChanged and draft.stamp ~= Stamp(key) then
                draft.stamp = Stamp(key) -- saving again goes ahead
                self.error:SetText(("Someone else just changed %s. Save again to replace their version."):format(
                    Profiles.Raid(key).name))
                return
            end
        end
        for key, draft in pairs(self.drafts) do
            if draft.isChanged and not RaidProfiles.Save(key, draft.data) then
                self.error:SetText("The profile could not be saved.")
                return
            end
            draft.isChanged, draft.stamp = nil, Stamp(key)
        end
        onDone()
    end
    pane:Hide()
    return pane
end
