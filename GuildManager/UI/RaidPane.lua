-- Raids tab: the list of raids, and the roster and required items of the selected one.
local _, ns = ...

local UI, Raids, Profiles, Permissions = ns.UI, ns.Raids, ns.Profiles, ns.Permissions

local LIST_WIDTH = 270
local ROSTER, ITEMS = 1, 2
local LIST, CALENDAR, HISTORY = 1, 2, 3
local PLACE_HEADINGS = { going = "Going", standby = "Standby", maybe = "Maybe", no = "Can't come" }

local function CreateRaidRow(pane)
    return function(row)
        UI.MakeSelectable(row)
        row.title = UI.Label(row, "", "GameFontNormal")
        row.title:SetPoint("TOPLEFT", 8, -5)
        row.title:SetPoint("TOPRIGHT", -8, -5)
        row.title:SetWordWrap(false)
        row.time = UI.Label(row, "", "GameFontHighlightSmall")
        row.time:SetPoint("TOPLEFT", 8, -21)
        row.mine = UI.Label(row, "", "GameFontHighlightSmall")
        row.mine:SetPoint("TOPRIGHT", -8, -21)
        row.open = UI.Label(row, "", "GameFontDisableSmall")
        row.open:SetPoint("TOPLEFT", 8, -35)
        row:SetScript("OnClick", function() pane:Select(row.item.id) end)
    end
end

local function UpdateRaidRow(pane)
    return function(row, raid)
        row.selected:SetShown(raid.id == pane.selectedID)
        row.title:SetText(raid.d.t)
        local server = ns.FormatServerTime(raid.d.s)
        row.time:SetText(ns.FormatTime(raid.d.s) .. (server and (" |cff888888(%s server)|r"):format(server) or ""))
        row.open:SetText(Raids.OpenText(raid))
        row.mine:SetText(Raids.MyPlaceText(raid))
    end
end

local function CreateRosterRow(pane)
    return function(row)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(18, 18)
        row.icon:SetPoint("LEFT", 4, 0)
        row.name = UI.Label(row, "", "GameFontHighlightSmall")
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        row.name:SetWidth(120)
        row.name:SetWordWrap(false)
        row.status = UI.Label(row, "", "GameFontHighlightSmall")
        row.status:SetPoint("LEFT", row.name, "RIGHT", 4, 0)
        row.status:SetWidth(86)
        row.status:SetWordWrap(false)

        local function TogglePick(pick)
            return function()
                local entry = row.item
                Raids.SetPick(pane.raid, entry.name, entry.pick ~= pick and pick or nil)
            end
        end
        row.standby = UI.Button(row, "Standby", 66, TogglePick("b"))
        row.standby:SetPoint("RIGHT", -2, 0)
        row.confirm = UI.Button(row, "Confirm", 64, TogglePick("c"))
        row.confirm:SetPoint("RIGHT", row.standby, "LEFT", -2, 0)

        row.note = UI.Label(row, "", "GameFontDisableSmall")
        row.note:SetPoint("LEFT", row.status, "RIGHT", 4, 0)
        row.note:SetWordWrap(false)
        row:SetScript("OnEnter", function()
            local note = row.item.signup and row.item.signup.d.n
            if not note or note == "" then return end
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            GameTooltip:SetText(row.item.name)
            GameTooltip:AddLine(note, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", GameTooltip_Hide)
    end
end

local function DescribeStatus(entry)
    if entry.place == "no" then return "|cff888888Can't come|r" end
    if entry.outdated then return "|cffffd100Time changed|r" end
    if entry.place == "standby" then return ("|cffff8040Standby #%d|r"):format(entry.queue) end
    if entry.place == "maybe" then return "|cffffd100Maybe|r" end
    return entry.pick == "c" and "|cff40ff40Confirmed|r" or "Signed up"
end

-- The roster with a heading above each group.
local function WithHeadings(roster)
    local counts, rows, last = {}, {}, nil
    for _, entry in ipairs(roster) do
        counts[entry.place] = (counts[entry.place] or 0) + 1
    end
    for _, entry in ipairs(roster) do
        if entry.place ~= last then
            last = entry.place
            table.insert(rows, { heading = ("%s (%d)"):format(PLACE_HEADINGS[last], counts[last]) })
        end
        table.insert(rows, entry)
    end
    return rows
end

local function UpdateRosterRow(pane)
    return function(row, entry)
        row.icon:SetShown(not entry.heading)
        if entry.heading then
            row.name:SetText("|cffffd100" .. entry.heading .. "|r")
            row.status:SetText("")
            row.note:SetText("")
            row.confirm:Hide()
            row.standby:Hide()
            return
        end
        local signup = entry.signup.d
        row.icon:SetAtlas(Raids.Role(signup.ro).atlas)
        row.name:SetText(UI.PlayerName(entry.name, signup.c))
        row.status:SetText(DescribeStatus(entry))
        row.note:SetText(signup.n)
        local canPick = Raids.IsMine(pane.raid) and (entry.place == "going" or entry.place == "standby")
        row.confirm:SetShown(canPick)
        row.standby:SetShown(canPick and (entry.place == "going" or entry.pick == "b"))
        row.confirm:SetText(entry.pick == "c" and "Undo" or "Confirm")
        row.standby:SetText(entry.pick == "b" and "Undo" or "Standby")
        row.note:SetPoint("RIGHT", canPick and row.confirm or row, canPick and "LEFT" or "RIGHT", -4, 0)
    end
end

local function CreateNeedRow(pane)
    return function(row)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(24, 24)
        row.icon:SetPoint("LEFT", 6, 0)
        -- The leader asks on behalf of the raid, everyone else for themselves.
        row.request = UI.Button(row, "Ask guild", 80, function()
            local item, raid = row.item, pane.raid
            ns.OpenRequestForm({
                item = { i = item.i, n = item.n, q = math.max(1, row.missing) },
                note = "For " .. raid.d.t, isGuild = Raids.IsMine(raid),
            })
        end)
        row.request:SetPoint("RIGHT", -4, 0)
        row.have = UI.Label(row, "", "GameFontHighlightSmall")
        row.have:SetPoint("RIGHT", row.request, "LEFT", -8, 0)
        row.have:SetWidth(120)
        row.name = UI.Label(row, "", "GameFontHighlight")
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
        row.name:SetPoint("RIGHT", row.have, "LEFT", -6, 0)
        row.name:SetWordWrap(false)
        row:SetScript("OnEnter", function() UI.ShowItemTooltip(row, row.item) end)
        row:SetScript("OnLeave", GameTooltip_Hide)
    end
end

local function UpdateNeedRow(pane)
    return function(row, item)
        -- Section headings share the list with items.
        row.icon:SetShown(not item.heading)
        if item.heading then
            row.name:SetText("|cffffd100" .. item.heading .. "|r")
            row.have:SetText("")
            row.request:Hide()
            return
        end
        row.icon:SetTexture(UI.ItemIcon(item))
        row.name:SetText(("%s x%d"):format(UI.ItemName(item), item.q))
        if not item.i then
            -- Typed by hand, so there's no item to count.
            row.missing = item.q
            row.have:SetText("|cff888888Check yourself|r")
        else
            local count = C_Item.GetItemCount(item.i, true)
            row.missing = math.max(0, item.q - count)
            row.have:SetText(("%sYou have %d / %d|r"):format(
                row.missing == 0 and "|cff40ff40" or "|cffff4040", count, item.q))
        end
        row.request:SetShown(row.missing > 0 or Raids.IsMine(pane.raid))
    end
end

-- Specs grouped by class, with the player's own class first.
local function SpecOptions()
    local options = {}
    local function AddClass(class)
        table.insert(options, { title = class.name })
        for _, spec in ipairs(Profiles.SPECS) do
            if spec.class == class.key then table.insert(options, { key = spec.key, name = spec.name }) end
        end
    end
    for _, class in ipairs(Profiles.CLASSES) do
        if class.key == ns.myClass then AddClass(class) end
    end
    for _, class in ipairs(Profiles.CLASSES) do
        if class.key ~= ns.myClass then AddClass(class) end
    end
    return options
end

-- What a spec should bring: the leader's required items, then the class list.
local function ItemsFor(raid, spec)
    local rows = {}
    for _, item in ipairs(raid.d.c) do
        if Profiles.AppliesTo(item, spec) then
            if not rows[1] then table.insert(rows, { heading = "Required for this raid" }) end
            table.insert(rows, item)
        end
    end
    local profile = Profiles.Raid(raid.d.pf)
    if profile then
        table.insert(rows, { heading = "Recommended for " .. spec.name })
        for _, item in ipairs(Profiles.Consumables(profile, spec)) do table.insert(rows, item) end
    end
    return rows
end

local function CreateSignupBar(detail, pane)
    local bar = CreateFrame("Frame", nil, detail)
    bar:SetHeight(56)
    local roles = {}
    for _, role in ipairs(Raids.ROLES) do
        table.insert(roles, { key = role.key, name = role.name })
    end
    bar.role = UI.Dropdown(bar, 100, roles, function()
        if pane.raid then pane.detail:RefreshPlace(pane.raid) end
    end)
    bar.role:SetPoint("TOPLEFT", 6, -2)
    bar.note = UI.EditBox(bar, 340, "Note for the leader (optional)", 80)
    bar.note:SetPoint("LEFT", bar.role, "RIGHT", 18, 0)

    local function Answer(status)
        return function()
            bar.note:ClearFocus()
            Raids.SignUp(pane.raid, bar.role.value, status, bar.note:GetText())
        end
    end
    bar.yes = UI.Button(bar, "Sign up", 80, Answer("y"))
    bar.yes:SetPoint("BOTTOMLEFT", 6, 2)
    bar.standby = UI.Button(bar, "Standby only", 96, Answer("s"))
    bar.standby:SetPoint("LEFT", bar.yes, "RIGHT", 4, 0)
    bar.maybe = UI.Button(bar, "Maybe", 66, Answer("m"))
    bar.maybe:SetPoint("LEFT", bar.standby, "RIGHT", 4, 0)
    bar.no = UI.Button(bar, "Can't come", 90, Answer("n"))
    bar.no:SetPoint("LEFT", bar.maybe, "RIGHT", 4, 0)
    bar.withdraw = UI.Button(bar, "Remove answer", 110, function()
        Raids.Withdraw(pane.raid)
    end)
    bar.withdraw:SetPoint("LEFT", bar.no, "RIGHT", 4, 0)

    -- Only when another raid is selected, so a refresh never overwrites typing.
    function bar:Load(raid)
        local signup = Raids.MySignup(raid)
        self.role:SetValue(signup and signup.d.ro or Profiles.MySpec().role)
        self.note:SetText(signup and signup.d.n or "")
    end
    return bar
end

local function CreateDetail(parent, pane)
    local detail = CreateFrame("Frame", nil, parent)

    detail.title = UI.Label(detail, "", "GameFontNormalLarge")
    detail.title:SetPoint("TOPLEFT", 10, -10)
    detail.title:SetPoint("TOPRIGHT", -10, -10)
    detail.title:SetWordWrap(false)
    detail.time = UI.Label(detail, "", "GameFontHighlight")
    detail.time:SetPoint("TOPLEFT", 10, -32)
    detail.leader = UI.Label(detail, "", "GameFontDisableSmall")
    detail.leader:SetPoint("LEFT", detail.time, "RIGHT", 8, 0)
    detail.leader:SetPoint("RIGHT", detail, "RIGHT", -10, 0)
    detail.leader:SetWordWrap(false)
    detail.slots = UI.Label(detail, "", "GameFontHighlight")
    detail.slots:SetPoint("TOPLEFT", 10, -52)
    detail.notes = UI.Label(detail, "", "GameFontHighlightSmall")
    detail.notes:SetPoint("TOPLEFT", 10, -72)
    detail.notes:SetPoint("TOPRIGHT", -10, -72)
    detail.notes:SetHeight(36)
    detail.notes:SetJustifyV("TOP")

    -- Leader buttons
    detail.edit = UI.Button(detail, "Edit", 60, function() pane:Edit(pane.raid) end)
    detail.edit:SetPoint("TOPLEFT", 8, -110)
    detail.invite = UI.Button(detail, "Invite roster", 100, function() Raids.InviteRoster(pane.raid) end)
    detail.invite:SetPoint("LEFT", detail.edit, "RIGHT", 4, 0)
    detail.cancel = UI.Button(detail, "Cancel raid", 100, function()
        local id, title = pane.raid.id, pane.raid.d.t
        UI.Confirm(("Cancel %s for everyone?"):format(title), "Cancel raid", function() Raids.Cancel(id) end)
    end)
    detail.cancel:SetPoint("LEFT", detail.invite, "RIGHT", 4, 0)
    detail.whisper = UI.Button(detail, "Whisper leader", 120, function()
        ChatFrameUtil.SendTell(pane.raid.a)
    end)
    detail.whisper:SetPoint("TOPLEFT", 8, -110)

    detail.place = UI.Label(detail, "", "GameFontHighlightSmall")
    detail.place:SetPoint("TOPLEFT", 284, -114)
    detail.place:SetPoint("TOPRIGHT", -10, -114)

    -- Roster and Required items panes
    local body = CreateFrame("Frame", nil, detail, "InsetFrameTemplate")
    body:SetPoint("TOPLEFT", 6, -166)
    body:SetPoint("BOTTOMRIGHT", -6, 66)
    detail.tabHolder = CreateFrame("Frame", nil, detail)
    detail.tabHolder:SetSize(300, 24)
    detail.tabHolder:SetPoint("BOTTOMLEFT", body, "TOPLEFT", 6, 0)
    detail.view = ROSTER
    local tabs = UI.Tabs(detail.tabHolder, { "Roster", "Required items" }, "PanelTopTabButtonTemplate",
        function(index)
            detail.view = index
            detail:ShowView()
        end)
    tabs[1]:SetPoint("BOTTOMLEFT")
    detail.itemsTab = tabs[ITEMS]

    detail.roster = UI.List(body, 24, CreateRosterRow(pane), UpdateRosterRow(pane))
    detail.roster:SetPoint("TOPLEFT", 4, -4)
    detail.roster:SetPoint("BOTTOMRIGHT", -4, 4)
    detail.items = UI.List(body, 32, CreateNeedRow(pane), UpdateNeedRow(pane))
    detail.items:SetAllPoints(detail.roster)
    detail.spec = UI.Dropdown(detail, 170, SpecOptions(), function(key)
        Profiles.RememberSpec(key)
        detail:RefreshItems(pane.raid)
    end)
    detail.spec:SetPoint("BOTTOMRIGHT", body, "TOPRIGHT", -2, 2)

    function detail:RefreshItems(raid)
        self.items:SetItems(ItemsFor(raid, Profiles.Spec(self.spec.value)), "Nothing is required for this raid.")
    end

    -- Only when another raid is selected, or our own role changes.
    function detail:LoadSpec(raid)
        local signup = Raids.MySignup(raid)
        self.specRole = signup and signup.d.ro
        self.spec:SetValue(Profiles.MySpec(self.specRole).key)
    end

    detail.signup = CreateSignupBar(detail, pane)
    detail.signup:SetPoint("BOTTOMLEFT", 6, 6)
    detail.signup:SetPoint("BOTTOMRIGHT", -6, 6)

    function detail:ShowView()
        self.roster:SetShown(self.view == ROSTER)
        self.items:SetShown(self.view == ITEMS)
        self.spec:SetShown(self.view == ITEMS)
    end

    -- Our own place, or a warning that the chosen role is full.
    function detail:RefreshPlace(raid)
        local entry, text = Raids.MyPlace(raid), ""
        if entry and entry.place == "standby" then
            text = ("|cffff8040You are standby #%d (%s).|r"):format(entry.queue, Raids.Role(entry.signup.d.ro).name)
        elseif entry and entry.place == "going" then
            text = "|cff40ff40You have a spot.|r"
        elseif not entry then
            local role = self.signup.role.value
            local slot = Raids.Slots(raid)[role]
            if slot.wanted > 0 and slot.open == 0 then
                text = Raids.Role(role).name .. " is full. Sign up to join the standby line."
            end
        end
        self.place:SetText(text)
    end

    function detail:Refresh(raid)
        local mine = Raids.IsMine(raid)
        self.title:SetText(raid.d.t)
        self.time:SetText(ns.FormatRaidTime(raid.d.s))
        self.leader:SetText("Led by " .. raid.a)
        self.notes:SetText(raid.d.n)
        local slots, parts = Raids.Slots(raid), {}
        for _, role in ipairs(Raids.ROLES) do
            local slot = slots[role.key]
            table.insert(parts, ("|A:%s:16:16|a %s %s%d/%d|r%s"):format(role.atlas, role.name,
                slot.open == 0 and "|cff40ff40" or "|cffffd100", slot.filled, slot.wanted,
                slot.standby > 0 and (" |cffff8040+%d|r"):format(slot.standby) or ""))
        end
        self.slots:SetText(table.concat(parts, "    "))
        for _, button in ipairs({ self.edit, self.invite, self.cancel }) do button:SetShown(mine) end
        self.whisper:SetShown(not mine)
        self.roster:SetItems(WithHeadings(Raids.Roster(raid)), "Nobody has answered yet.")

        local signup = Raids.MySignup(raid)
        if signup and signup.d.ro ~= self.specRole then self:LoadSpec(raid) end
        self:RefreshItems(raid)
        self.signup.withdraw:SetShown(signup ~= nil)
        self.signup.yes:SetText(signup and signup.d.st == "y" and "Update" or "Sign up")
        self:RefreshPlace(raid)
        self:ShowView()
    end
    return detail
end

function ns.CreateRaidPane(parent)
    local pane = CreateFrame("Frame", nil, parent)

    -- List, Calendar and History views
    local holder = CreateFrame("Frame", nil, pane)
    holder:SetPoint("TOPLEFT", 8, -4)
    holder:SetSize(300, 24)
    local tabs = UI.Tabs(holder, { "List", "Calendar", "History" }, "PanelTopTabButtonTemplate", function(index)
        pane:ShowView(index)
    end)
    tabs[1]:SetPoint("BOTTOMLEFT")
    pane.view = LIST
    local listView = CreateFrame("Frame", nil, pane)
    listView:SetPoint("TOPLEFT", 0, -28)
    listView:SetPoint("BOTTOMRIGHT")
    pane.week = ns.CreateRaidWeek(pane, function(raidID)
        pane:Select(raidID)
        pane:ShowView(LIST)
    end, function(day)
        pane:Edit(nil, day)
        pane:ShowView(LIST)
    end)
    pane.week:SetAllPoints(listView)
    pane.week:Hide()
    pane.history = ns.CreateHistoryPane(pane)
    pane.history:SetAllPoints(listView)
    pane.history:Hide()

    pane.list = UI.List(listView, 52, CreateRaidRow(pane), UpdateRaidRow(pane))
    pane.list:SetPoint("TOPLEFT", 4, -4)
    pane.list:SetPoint("BOTTOMLEFT", 4, 34)
    pane.list:SetWidth(LIST_WIDTH)
    local permissions = UI.Button(listView, "Permissions", 100, function()
        pane.form:Hide()
        pane.permissions:Show()
        pane:Refresh()
    end)
    permissions:SetPoint("BOTTOMLEFT", 6, 8)
    pane.create = UI.Button(listView, "New raid", 120, function() pane:Edit(nil) end)
    pane.create:SetPoint("LEFT", permissions, "RIGHT", 4, 0)
    pane.noCreate = UI.Label(listView, "Your rank can't create raids", "GameFontDisableSmall")
    pane.noCreate:SetPoint("LEFT", permissions, "RIGHT", 8, 0)

    local right = CreateFrame("Frame", nil, listView)
    right:SetPoint("TOPLEFT", LIST_WIDTH + 8, 0)
    right:SetPoint("BOTTOMRIGHT")
    pane.detail = CreateDetail(right, pane)
    pane.detail:SetAllPoints()
    pane.form = ns.CreateRaidForm(right, function(raidID)
        pane.form:Hide()
        if raidID then
            pane:Select(raidID)
        else
            pane:Refresh()
        end
    end)
    pane.form:SetAllPoints()
    pane.permissions = ns.CreatePermissionPane(right, function()
        pane.permissions:Hide()
        pane:Refresh()
    end)
    pane.permissions:SetAllPoints()
    pane.hint = UI.Label(right, "Choose a raid on the left, or create one.", "GameFontDisable")
    pane.hint:SetPoint("CENTER")

    function pane:Select(raidID)
        self.selectedID = raidID
        self.form:Hide()
        self.permissions:Hide()
        local raid = ns.Store.Get(raidID)
        if raid then
            self.detail.signup:Load(raid)
            self.detail:LoadSpec(raid)
        end
        self:Refresh()
    end

    function pane:Edit(raid, day)
        self.permissions:Hide()
        self.form:Open(raid, day)
        self:Refresh()
    end

    function pane:ShowView(view)
        self.view = view
        PanelTemplates_SetTab(holder, view)
        listView:SetShown(view == LIST)
        self.week:SetShown(view == CALENDAR)
        self.history:SetShown(view == HISTORY)
        self:Refresh()
    end

    function pane:Refresh()
        if self.view == CALENDAR then
            self.week:Refresh()
            return
        elseif self.view == HISTORY then
            self.history:Refresh()
            return
        end
        local raids = Raids.List()
        self.raid = nil
        for _, raid in ipairs(raids) do
            if raid.id == self.selectedID then self.raid = raid end
        end
        local editing = self.form:IsShown() or self.permissions:IsShown()
        if not self.raid and raids[1] and not editing then
            self.selectedID = raids[1].id
            self.raid = raids[1]
            self.detail.signup:Load(self.raid)
            self.detail:LoadSpec(self.raid)
        end
        local canCreate = Permissions.CanCreateRaids(ns.me)
        self.create:SetShown(canCreate)
        self.noCreate:SetShown(not canCreate)
        if self.permissions:IsShown() then self.permissions:Refresh() end
        self.list:SetItems(raids, "No raids planned. " .. Permissions.Describe())
        self.detail:SetShown(not editing and self.raid ~= nil)
        self.hint:SetShown(not editing and not self.raid)
        if self.raid and not editing then
            self.detail:Refresh(self.raid)
        end
    end
    return pane
end
