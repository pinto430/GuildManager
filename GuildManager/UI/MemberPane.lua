-- Members tab: a view of the characters with their level and specs, and one of the professions
-- (see ProfessionPane.lua).
local _, ns = ...

local UI, Members, Profiles, Permissions = ns.UI, ns.Members, ns.Profiles, ns.Permissions

local LIST_WIDTH = 440
local HAS, LACKS = "|A:common-icon-checkmark:14:14|a", "|A:common-icon-redx:14:14|a"

local function OnlineText(name)
    return Permissions.IsOnline(name) and "|cff40ff40Online|r" or "|cff888888Offline|r"
end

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

local function CreateMemberRow(pane)
    return function(row)
        UI.MakeSelectable(row)
        row.name = UI.Label(row, "", "GameFontHighlight")
        row.name:SetPoint("LEFT", 8, 0)
        row.name:SetWidth(155)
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
            pane.selectedID = row.item.id
            pane:Refresh()
        end)
    end
end

local function UpdateMemberRow(pane)
    return function(row, record)
        local data = record.d
        row.selected:SetShown(record == pane.selected)
        row.name:SetText(UI.PlayerName(record.a, data.c))
        row.level:SetText(tostring(data.l))
        row.spec:SetText(SpecName(data.s) .. (data.o and " / " .. SpecName(data.o) or ""))
        row.online:SetText(OnlineText(record.a))
    end
end

-- Details -----------------------------------------------------------------------------------

local FIELDS = { "Level", "Primary spec", "Secondary", "Professions", "Raids" }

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

local function CreateDetail(parent, pane)
    local detail = CreateFrame("Frame", nil, parent)
    detail.name = UI.Label(detail, "", "GameFontNormalLarge")
    detail.name:SetPoint("TOPLEFT", 10, -12)
    detail.name:SetPoint("TOPRIGHT", -106, -12)
    detail.name:SetWordWrap(false)
    detail.status = UI.Label(detail, "", "GameFontDisableSmall")
    detail.status:SetPoint("TOPLEFT", 10, -34)
    detail.whisper = UI.Button(detail, "Whisper", 90, function() ChatFrameUtil.SendTell(pane.selected.a) end)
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
    end

    local heading = UI.Label(detail, "Attunements and keys", "GameFontNormal")
    heading:SetPoint("TOPLEFT", 10, -168)
    local note = UI.Label(detail, "For Onyxia everyone needs their own. In dungeons, one key opens the door "
        .. "for the group.", "GameFontDisableSmall")
    note:SetPoint("TOPLEFT", 10, -186)
    note:SetPoint("TOPRIGHT", -8, -186)
    local body = CreateFrame("Frame", nil, detail, "InsetFrameTemplate")
    body:SetPoint("TOPLEFT", 6, -214)
    body:SetPoint("BOTTOMRIGHT", -6, 4)
    detail.attunements = ns.CreateAttunementList(body)
    detail.attunements:SetPoint("TOPLEFT", 4, -4)
    detail.attunements:SetPoint("BOTTOMRIGHT", -4, 4)

    function detail:Refresh(record)
        local name, data = record.a, record.d
        self.name:SetText(UI.PlayerName(name, data.c))
        self.status:SetText(("%s, updated %s"):format(OnlineText(name), ns.FormatTime(record.r)))
        self.whisper:SetShown(name ~= ns.me)
        self.change:SetShown(name == ns.me)
        local texts = {
            ("%d%s"):format(data.l, data.i > 0 and (", item level %d"):format(data.i) or ""),
            SpecName(data.s), data.o and SpecName(data.o) or "|cff888888None|r",
            ProfessionText(name), RaidText(name),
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
        local list = Members.List(self.filter.value, ns.CleanText(self.search:GetText(), 60))
        self.selected = nil
        for _, record in ipairs(list) do
            if record.id == self.selectedID then self.selected = record end
        end
        self.selected = self.selected or list[1]
        local shared = #Members.List("all", "")
        self.list:SetItems(list, shared > 0 and "Nobody matches."
            or "Nobody shared their character yet. Members appear here once they log in with this addon.")
        self.count:SetText(("Showing %d. %d of %d guild members use this addon."):format(
            #list, shared, GetNumGuildMembers()))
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
