-- Members tab: a view of the characters with their level and specs, and one of the professions
-- (see ProfessionPane.lua).
local _, ns = ...

local UI, Members, Profiles = ns.UI, ns.Members, ns.Profiles

local LIST_WIDTH = 440
local HAS, LACKS = "|A:common-icon-checkmark:14:14|a", "|A:common-icon-redx:14:14|a"

local function SpecName(key)
    local spec = Profiles.Spec(key)
    return spec and Profiles.ShortName(spec) or "|cff888888Not set|r"
end

-- Attunements and keys -------------------------------------------------------------------

local function CreateAttunementRow(row)
    row.state = UI.Label(row, "")
    row.state:SetPoint("LEFT", 6, 0)
    row.place = UI.Label(row, "", "GameFontHighlight")
    row.place:SetPoint("LEFT", 26, 0)
    row.name = UI.Label(row, "", "GameFontDisableSmall")
    row.name:SetPoint("RIGHT", -6, 0)
    row:SetScript("OnEnter", function() UI.ShowItemTooltip(row, row.item.attunement) end)
    row:SetScript("OnLeave", GameTooltip_Hide)
end

local function UpdateAttunementRow(row, item)
    row.state:SetText(item.has and HAS or LACKS)
    row.place:SetText(item.attunement.place)
    row.name:SetText(UI.ItemName(item.attunement))
end

-- A list of all attunements and keys, showing which of them someone has.
function ns.CreateAttunementList(parent)
    local list = UI.List(parent, 22, CreateAttunementRow, UpdateAttunementRow)
    function list:ShowMember(data)
        local items = {}
        for _, attunement in ipairs(Members.ATTUNEMENTS) do
            table.insert(items, { attunement = attunement, has = Members.Has(data, attunement.key) })
        end
        self:SetItems(items)
    end
    return list
end

-- The list of members ----------------------------------------------------------------------
--
-- One row per player, which opens to show their alts. A search or filter lists the matching
-- characters instead. A row is { record, alts = records or nil, isAlt }.

local function CreateMemberRow(pane)
    return function(row)
        UI.MakeSelectable(row)
        row.toggle = UI.Button(row, "", 22, function()
            local main = Members.MainOf(row.item.record.a)
            pane.opened[main] = not pane.opened[main] or nil
            pane.selectedID = row.item.record.id -- closing may hide the selected alt
            pane:Refresh()
        end)
        row.toggle:SetPoint("LEFT", 2, 0)
        row.name = UI.Label(row, "", "GameFontHighlight")
        row.name:SetWordWrap(false)
        row.level = UI.Label(row, "", "GameFontHighlightSmall")
        row.level:SetPoint("LEFT", 170, 0)
        row.spec = UI.Label(row, "", "GameFontHighlightSmall")
        row.spec:SetPoint("LEFT", 200, 0)
        row.spec:SetWidth(165)
        row.spec:SetWordWrap(false)
        row.online = UI.Label(row, "", "GameFontHighlightSmall")
        row.online:SetPoint("RIGHT", -8, 0)
        row:SetScript("OnClick", function()
            pane.selectedID = row.item.record.id
            pane:Refresh()
        end)
        row:SetScript("OnEnter", function()
            local name = row.item.record.a
            local names = Members.Characters(name)
            if #names == 1 then return end
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            GameTooltip:SetText(name)
            GameTooltip:AddLine("Main: " .. names[1], 1, 1, 1)
            GameTooltip:AddLine("Alts: " .. table.concat(names, ", ", 2), 1, 1, 1, true)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", GameTooltip_Hide)
    end
end

local function UpdateMemberRow(pane)
    return function(row, item)
        local record, data = item.record, item.record.d
        local hasAlts = item.alts ~= nil and item.alts[1] ~= nil
        row.toggle:SetShown(hasAlts)
        if hasAlts then row.toggle:SetText(pane.opened[Members.MainOf(record.a)] and "-" or "+") end
        row.name:SetPoint("LEFT", item.isAlt and 40 or 28, 0)
        row.name:SetWidth(item.isAlt and 124 or 136)
        row.selected:SetShown(record == pane.selected)
        row.name:SetText(UI.PlayerName(record.a, data.c)
            .. (Members.AltOf(record.a) and " |cff888888(alt)|r" or ""))
        row.level:SetText(tostring(data.l))
        row.spec:SetText(SpecName(data.s) .. (data.o and " / " .. SpecName(data.o) or ""))
        row.online:SetText(UI.OnlineText(record.a))
    end
end

-- Details -----------------------------------------------------------------------------------

local FIELDS = { "Level", "Primary spec", "Secondary", "Professions", "Raids", "Saved to", "Alts" }

local function ProfessionText(name)
    local parts = {}
    for _, record in ipairs(ns.Professions.List()) do
        if record.a == name then
            for _, entry in ipairs(record.d.p) do
                local special = ns.Professions.Specialization(entry)
                table.insert(parts, ("%s %d%s"):format(entry.n, entry.k, special and " (" .. special .. ")" or ""))
            end
        end
    end
    return parts[1] and table.concat(parts, ", ") or "|cff888888None shared|r"
end

local function RaidText(name)
    local attended, total, days = Members.Attendance(name)
    if total == 0 then return ("|cff888888None recorded in the last %d days|r"):format(days) end
    return ("%d of %d in the last %d days"):format(attended, total, days)
end

-- The label and value of the last field.
local function AltText(name)
    local main, names = Members.AltOf(name), Members.Characters(name)
    if main then return "Alt of", main end
    return "Alts", names[2] and table.concat(names, ", ", 2) or "|cff888888None linked|r"
end

local function CreateDetail(parent, pane)
    local detail = CreateFrame("Frame", nil, parent)
    detail.name = UI.Label(detail, "", "GameFontNormalLarge")
    detail.name:SetPoint("TOPLEFT", 10, -12)
    detail.name:SetPoint("TOPRIGHT", -106, -12)
    detail.name:SetWordWrap(false)
    detail.status = UI.Label(detail, "", "GameFontDisableSmall")
    detail.status:SetPoint("TOPLEFT", 10, -34)
    detail.whisper = UI.Button(detail, "Whisper", 90, function() UI.Whisper(pane.selected.a) end)
    detail.whisper:SetPoint("TOPRIGHT", -8, -10)
    detail.change = UI.Button(detail, "Set specs", 90, function() ns.OpenSetup("character") end)
    detail.change:SetPoint("TOPRIGHT", -8, -10)

    detail.values = {}
    for index, field in ipairs(FIELDS) do
        local label = UI.Label(detail, field)
        label:SetPoint("TOPLEFT", 10, -58 - (index - 1) * 20)
        local value = UI.Label(detail, "", "GameFontHighlightSmall")
        value:SetPoint("TOPLEFT", 96, -58 - (index - 1) * 20)
        value:SetPoint("TOPRIGHT", -8, -58 - (index - 1) * 20)
        value:SetWordWrap(false)
        detail.values[index] = value
        detail.lastLabel = label
    end

    local heading = UI.Label(detail, "Attunements and keys", "GameFontNormal")
    heading:SetPoint("TOPLEFT", 10, -208)
    local note = UI.Label(detail, "For Onyxia everyone needs their own. In dungeons, one key opens the door "
        .. "for the group.", "GameFontDisableSmall")
    note:SetPoint("TOPLEFT", 10, -226)
    note:SetPoint("TOPRIGHT", -8, -226)
    local body = CreateFrame("Frame", nil, detail, "InsetFrameTemplate")
    body:SetPoint("TOPLEFT", 6, -254)
    body:SetPoint("BOTTOMRIGHT", -6, 4)
    detail.attunements = ns.CreateAttunementList(body)
    detail.attunements:SetPoint("TOPLEFT", 4, -4)
    detail.attunements:SetPoint("BOTTOMRIGHT", -4, 4)

    function detail:Refresh(record)
        local name, data = record.a, record.d
        self.name:SetText(UI.PlayerName(name, data.c))
        self.status:SetText(("%s, updated %s"):format(UI.OnlineText(name, true), ns.FormatTime(record.r)))
        self.whisper:SetShown(Members.MainOf(name) ~= Members.MainOf(ns.me))
        self.change:SetShown(name == ns.me)
        local altLabel, alts = AltText(name)
        self.lastLabel:SetText(altLabel)
        local texts = {
            ("%d%s"):format(data.l, data.i > 0 and (", item level %d"):format(data.i) or ""),
            SpecName(data.s), data.o and SpecName(data.o) or "|cff888888None|r",
            ProfessionText(name), RaidText(name), ns.Lockouts.Describe(name), alts,
        }
        for index, value in ipairs(self.values) do value:SetText(texts[index]) end
        self.attunements:ShowMember(data)
    end
    return detail
end

local function Filters()
    local options = {
        { key = "all", name = "Everyone" },
        { title = "Either spec" },
        { key = "T", name = "Tanks" }, { key = "H", name = "Healers" }, { key = "D", name = "Damage" },
    }
    for _, group in ipairs({ { "Has", "+" }, { "Lacks", "-" } }) do
        table.insert(options, { title = group[1] })
        for _, attunement in ipairs(Members.ATTUNEMENTS) do
            table.insert(options, { key = group[2] .. attunement.key, name = group[1] .. ": " .. attunement.n })
        end
    end
    return options
end

local function CreateCharacterView(parent)
    local pane = CreateFrame("Frame", nil, parent)
    pane.opened = {} -- [main] = true if the alts are shown
    pane.search = UI.EditBox(pane, 200, "Search for a member, class or spec", 60)
    pane.search:SetPoint("TOPLEFT", 14, -10)
    pane.search:HookScript("OnTextChanged", function() pane:Refresh() end)
    pane.filter = UI.Dropdown(pane, 200, Filters(), function() pane:Refresh() end)
    pane.filter:SetPoint("TOPLEFT", 226, -8)

    pane.list = UI.List(pane, 24, CreateMemberRow(pane), UpdateMemberRow(pane))
    pane.list:SetPoint("TOPLEFT", 4, -40)
    pane.list:SetPoint("BOTTOMLEFT", 4, 28)
    pane.list:SetWidth(LIST_WIDTH)
    pane.count = UI.Label(pane, "", "GameFontDisableSmall")
    pane.count:SetPoint("BOTTOMLEFT", 10, 10)
    pane.detail = CreateDetail(pane, pane)
    pane.detail:SetPoint("TOPLEFT", LIST_WIDTH + 8, 0)
    pane.detail:SetPoint("BOTTOMRIGHT", 0, 28)

    function pane:Refresh()
        local filter, search = self.filter.value, ns.CleanText(self.search:GetText(), 60)
        local shared = #Members.List("all", "")
        local rows, count = {}, shared
        if filter == "all" and search == "" then
            for _, person in ipairs(Members.People()) do
                table.insert(rows, person)
                for _, alt in ipairs(self.opened[Members.MainOf(person.record.a)] and person.alts or {}) do
                    table.insert(rows, { record = alt, isAlt = true })
                end
            end
        else
            for _, record in ipairs(Members.List(filter, search)) do table.insert(rows, { record = record }) end
            count = #rows
        end
        self.selected = nil
        for _, row in ipairs(rows) do
            if row.record.id == self.selectedID then self.selected = row.record end
        end
        self.selected = self.selected or rows[1] and rows[1].record
        self.list:SetItems(rows, shared > 0 and "Nobody matches."
            or "Nobody shared their character yet. Members appear here once they log in with this addon.")
        self.count:SetText(("Showing %d. %d of %d guild members use this addon."):format(
            count, shared, GetNumGuildMembers()))
        self.detail:SetShown(self.selected ~= nil)
        if self.selected then self.detail:Refresh(self.selected) end
    end
    return pane
end

function ns.CreateMemberPane(parent)
    local pane = CreateFrame("Frame", nil, parent)
    local holder = CreateFrame("Frame", nil, pane)
    holder:SetPoint("TOPLEFT", 8, -4)
    holder:SetSize(300, 24)
    pane.views = { CreateCharacterView(pane), ns.CreateProfessionView(pane) }
    pane.view = 1
    for _, view in ipairs(pane.views) do
        view:SetPoint("TOPLEFT", 0, -28)
        view:SetPoint("BOTTOMRIGHT")
    end
    local tabs = UI.Tabs(holder, { "Characters", "Professions" }, "PanelTopTabButtonTemplate", function(index)
        pane.view = index
        pane:Refresh()
    end)
    tabs[1]:SetPoint("BOTTOMLEFT")

    function pane:Refresh()
        for index, view in ipairs(self.views) do view:SetShown(index == self.view) end
        self.views[self.view]:Refresh()
    end
    return pane
end
